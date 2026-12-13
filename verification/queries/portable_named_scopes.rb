# frozen_string_literal: true

require_relative "../models/portable_association_extensions"
require_relative "portable_model_queries"

module PortableNamedScopes
  def self.implicit_call?(node, name)
    node.is_a?(Prism::CallNode) && node.name == name && !node.receiver && !node.block && !node.safe_navigation?
  end

  def self.single(body)
    body.body.first if body.is_a?(Prism::StatementsNode) && body.body.one?
  end

  def self.keywords(call)
    args = call.arguments&.arguments
    return unless args&.one? && args.first.is_a?(Prism::KeywordHashNode)
    pairs = args.first.elements.map do |entry|
      return unless entry.is_a?(Prism::AssocNode) && entry.key.is_a?(Prism::SymbolNode)
      key = entry.key.unescaped
      return unless PortableSchema::IDENT.match?(key)
      [key, entry.value]
    end
    pairs.to_h if pairs.uniq(&:first).size == pairs.size && pairs.any?
  end

  def self.conditions(node, fields)
    if implicit_call?(node, :where)
      entries = keywords(node)
      operation = "where"
    elsif node.is_a?(Prism::CallNode) && !node.block && node.name == :not && !node.safe_navigation? &&
        implicit_call?(node.receiver, :where) && !node.receiver.arguments
      entries = keywords(node)
      operation = "where.not"
    end
    return unless entries && entries.keys.all? { fields.key?(_1) } && entries.values.all?(Prism::NilNode)
    { operation:, fields: entries.keys }
  end

  def self.sort_methods(block, columns, reserved)
    return [] unless block
    return unless block.is_a?(Prism::BlockNode) && !block.parameters && block.body.is_a?(Prism::StatementsNode)
    methods = block.body.body.map do |method|
      return unless method.is_a?(Prism::DefNode) && !method.receiver && !method.parameters
      name = method.name.to_s
      return if reserved.include?(name) || !name.match?(PortableSchema::IDENT)
      call = single(method.body)
      return unless implicit_call?(call, :order)
      order = keywords(call)
      return unless order && (order.keys - columns).empty? &&
        order.values.all? { _1.is_a?(Prism::SymbolNode) && %w[asc desc].include?(_1.unescaped) }
      { name:, order: order.transform_values(&:unescaped), line: method.location.start_line }
    end
    methods if methods.any? && methods.uniq { _1.fetch(:name) }.size == methods.size
  end

  # The number of required positional parameters of a scope's lambda, or nil
  # when it takes any other kind, which this contract does not type.
  def self.plain_arity(body)
    return 0 unless body.parameters
    params = body.parameters.is_a?(Prism::BlockParametersNode) ? body.parameters.parameters : nil
    return unless params && body.parameters.locals.empty?
    return unless params.optionals.empty? && !params.rest && params.posts.empty? && params.keywords.empty? &&
      !params.keyword_rest && !params.block && params.requireds.all?(Prism::RequiredParameterNode)
    params.requireds.size
  end

  def self.scope(call, owner, fields, columns, reserved)
    args = call.arguments&.arguments
    return unless !call.receiver && !call.safe_navigation? && args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
    name = args.first.unescaped
    return if reserved.include?(name) || !name.match?(PortableSchema::IDENT)
    body = args.last
    return unless body.is_a?(Prism::LambdaNode)
    arity = plain_arity(body)
    # Any other block-less lambda is a plain scope: Rails runs its body on
    # the model's relation, so the body is checked as returning the model's
    # query, and the scope gives that query back on the class and on it.
    plain = { owner:, name:, line: call.location.start_line, filter: nil, methods: [], plain: true,
      arity:, interface: "::#{owner}::_Query", implementation: nil } if arity && !call.block
    return plain if body.parameters
    filter = conditions(single(body.body), fields) or return plain
    extension = sort_methods(call.block, columns, reserved) or return plain
    stem = name.split("_").map(&:capitalize).join
    { owner:, name:, line: call.location.start_line, filter:, methods: extension,
      interface: "::#{owner}::_#{stem}Scope", implementation: ("::#{owner}::#{stem}Extension" if call.block) }
  end

  def self.scan(files, models, evidence)
    return [] unless evidence["scope"]
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    reserved = evidence.fetch("reserved_relation_methods")
    models.flat_map do |model|
      owner = model.fetch(:name)
      path, node = groups.fetch(owner).first
      statements = node.body&.body || []
      calls = statements.grep(Prism::CallNode).select { _1.name == :scope && !_1.receiver }
      fields = model.fetch(:query_types)
      methods = statements.grep(Prism::DefNode).map { _1.name.to_s }
      rows = calls.filter_map { scope(_1, owner, fields, model.fetch(:order_columns), reserved + methods) }
      rows = rows.group_by { _1.fetch(:name) }.values.select(&:one?).flatten
      rows.reject! { |row| row[:implementation] && !files.fetch(path).lines.fetch(row.fetch(:line) - 1).rstrip.end_with?(" do") }
      next [] unless rows.size == calls.size
      rows.map { _1.merge(path:, sha256: Digest::SHA256.hexdigest(files.fetch(path))) }
    end
  end

  def self.probe(signature, rows)
    row = rows.find { _1.fetch(:methods).any? }
    return { accepted: 0, rejected: 0 } unless row
    owner, name, query = row.values_at(:owner, :name, :interface)
    method = row.fetch(:methods).first.fetch(:name)
    field = row.fetch(:filter).fetch(:fields).first
    ruby = <<~RUBY
      class SigfactoryNamedScopeProbe
        def scoped = ::#{owner}.#{name}.where(#{field}: nil).#{method}
        def ordered = ::#{owner}.#{name}.#{method}.count
        def plain = ::#{owner}.where(#{field}: nil).#{method}
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryNamedScopeProbe
        def scoped: () -> #{query}
        def ordered: () -> ::Integer
        def plain: () -> #{query}
      end
    RBS
    diagnostics = Portable.measure({ "app/named_scope_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[4, "Ruby::NoMethod"]]
    raise "Unexpected named scope diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: 1 }
  end

  def self.render(signature, files, copies, model_report)
    rows = scan(files, model_report.fetch(:models, []), model_report.fetch(:observation, {}))
    return [signature, copies, rows] if rows.empty?
    declarations = RBS::Parser.parse_signature(signature).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
    rbs = signature.dup
    annotated = copies.dup
    rows.group_by { _1.fetch(:owner) }.each do |owner, scopes|
      target = "::#{owner}"
      commands = []
      readers = []
      plain = scopes.select { _1[:plain] }.map do |row|
        params = (["untyped"] * row.fetch(:arity)).join(", ")
        commands << "(:#{row.fetch(:name)}, ^(#{params}) [self: #{target}::_Query] -> #{target}::_Query) -> void"
        readers << "  def self.#{row.fetch(:name)}: (#{params}) -> #{target}::_Query\n"
        "  def #{row.fetch(:name)}: (#{params}) -> #{target}::_Query\n"
      end
      PortableModelQueries.add_methods(rbs, "interface #{target}::_Query", plain.join) if plain.any?
      scopes.reject { _1[:plain] }.each do |row|
        name = row.fetch(:name)
        query = row.fetch(:interface)
        chain = "#{query}WhereChain"
        methods = row.fetch(:methods)
        commands << "(:#{name}, ^() [self: #{target}::_Query] -> #{target}::_Query)"
        if row[:implementation]
          commands[-1] += " { () [self: singleton(#{row[:implementation]})] -> void }"
          impl = methods.map { "  def #{_1.fetch(:name)}: () -> #{target}::_Query\n" }.join
          rbs << "module #{row[:implementation]} : #{target}::_Query\n#{impl}end\n"
          file = row.fetch(:path)
          lines = annotated.fetch(file).lines
          lines.fetch(row.fetch(:line) - 1).sub!(/(?=\r?\n|\z)/, " # @implements #{row[:implementation]}")
          annotated[file] = lines.join
        end
        commands[-1] += " -> void"
        readers << "  def self.#{name}: () -> #{query}\n"
        replacements = { "#{target}::_Query" => query, "#{target}::_WhereChain" => chain }
        ordinary = PortableAssociationExtensions.members(declarations.fetch("#{target}::_Query"), replacements, %i[where order limit includes])
        negation = PortableAssociationExtensions.members(declarations.fetch("#{target}::_WhereChain"), replacements, [:not])
        extension = methods.map { "  def #{_1.fetch(:name)}: () -> #{query}\n" }.join
        rbs << "interface #{query}\n#{ordinary}#{extension}end\ninterface #{chain}\n#{negation}end\n"
      end
      PortableModelQueries.add_methods(rbs, PortableSchema.header(rbs, target),
        "  def self.scope: #{commands.join("\n    | ")}\n#{readers.join}")
    end
    [rbs, annotated, rows]
  end
end

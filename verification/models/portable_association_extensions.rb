# frozen_string_literal: true

require "rbs"
require_relative "../values/portable_constants"

module PortableAssociationExtensions
  def self.extension_name(call)
    return unless call.name == :has_many && !call.receiver && !call.block
    args = call.arguments&.arguments || []
    options = args.last
    return unless options.is_a?(Prism::KeywordHashNode)
    entry = options.elements.find { _1.is_a?(Prism::AssocNode) && _1.key.slice == "extend:" }
    entry.value.slice if entry&.value.is_a?(Prism::ConstantReadNode)
  end

  def self.module_contract(node, reserved)
    statements = node.body&.body || []
    return if statements.empty?
    methods = statements.map do |method|
      return unless method.is_a?(Prism::DefNode) && !method.receiver && !method.parameters
      name = method.name.to_s
      return unless name.match?(/\A[a-z_]\w*[!?]?\z/) && !reserved.include?(name)
      body = method.body
      return unless body.is_a?(Prism::StatementsNode) && body.body.one?
      type = PortableConstants.scalar(body.body.first) or return
      { name:, type:, line: method.location.start_line }
    end
    methods if methods.uniq { _1.fetch(:name) }.size == methods.size
  end

  def self.modules(files, reserved)
    definitions = files.select { |path, _| path.start_with?("app/models/", "lib/") }.flat_map do |path, source|
      PortableSchema.parse(source).grep(Prism::ModuleNode).filter_map do |node|
        name = node.constant_path.slice
        [name, path, node] if name.match?(/\A[A-Z]\w*\z/)
      end
    end
    definitions.group_by(&:first).filter_map do |name, rows|
      next unless rows.one?
      _, path, node = rows.first
      methods = module_contract(node, reserved)
      [name, { path:, sha256: Digest::SHA256.hexdigest(files.fetch(path)), methods: }] if methods
    end.to_h
  end

  def self.enrich(files, models, schema, observation)
    return [] unless observation["extension"]
    extensions = modules(files, observation.fetch("reserved_relation_methods"))
    return [] if extensions.empty?
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    tables = PortableSchema.tables(schema)
    models.flat_map do |owner|
      name = owner.fetch(:owner)
      klass = groups.fetch(name).first.last
      calls = (klass.body&.body || []).grep(Prism::CallNode)
      owner.fetch(:associations).filter_map do |edge|
        next unless edge[:reason] == "unsupported options"
        call = calls.find { _1.name == :has_many && _1.location.start_line == edge[:line] }
        next unless call
        arguments = call.arguments.arguments.drop(1)
        scope = arguments.first if arguments.first.is_a?(Prism::LambdaNode)
        next if scope && !PortableModelQueries.order_columns(scope)
        module_name = extension_name(call)
        implementation = extensions[module_name]
        next unless implementation
        verified = PortableSchema.edge(owner, call, models, tables, extension: module_name)
        next unless verified[:type] && edge.fetch(:name).match?(/\A[a-z][a-z_0-9]*\z/)
        association = edge.fetch(:name)
        stem = association.split("_").map(&:capitalize).join
        collection = "::#{name}::_#{stem}"
        edge.merge!(verified, reason: nil, extension: module_name, type: "(#{collection} & ::#{module_name})")
        { owner: name, association:, module: module_name, interface: collection,
          target: verified.fetch(:target), line: edge.fetch(:line), **implementation }
      end
    end
  end

  def self.signatures(rows)
    modules = rows.uniq { _1.fetch(:module) }.map do |row|
      methods = row.fetch(:methods).map { "  def #{_1.fetch(:name)}: () -> #{_1.fetch(:type)}\n" }.join
      self_type = " : #{row.fetch(:interface)}" if row[:block]
      "module ::#{row.fetch(:module)}#{self_type}\n#{methods}end\n"
    end
    interfaces = rows.map { "interface #{_1.fetch(:interface)}\n  include ::#{_1.fetch(:target)}::_Rows\nend\n" }
    (modules + interfaces).join
  end

  def self.probe(signature, rows, models)
    row = rows.find { |edge| edge[:refined] && models.any? { _1[:name] == edge[:target] && _1[:collection] && _1[:fields].key?("id") } }
    return { accepted: 0, rejected: 0 } unless row
    owner, association, target = row.values_at(:owner, :association, :target)
    method, type = row.fetch(:methods).first.values_at(:name, :type)
    ruby = <<~RUBY
      class SigfactoryAssociationExtensionProbe
        def direct(owner) = owner.#{association}.#{method}
        def filtered(owner) = owner.#{association}.where(id: 1).#{method}
        def chained(owner) = owner.#{association}.where.not(id: 1).order(:id).limit(1).#{method}
        def created(owner) = owner.#{association}.create!
        def unrelated = ::#{target}.where(id: 1).#{method}
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryAssociationExtensionProbe
        def direct: (::#{owner}) -> #{type}
        def filtered: (::#{owner}) -> #{type}
        def chained: (::#{owner}) -> #{type}
        def created: (::#{owner}) -> ::#{target}
        def unrelated: () -> #{type}
      end
    RBS
    diagnostics = Portable.measure({ "app/association_extension_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[6, "Ruby::NoMethod"]]
    raise "Unexpected association extension diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 4, rejected: expected.size }
  end

  # A relation that select or reselect spawns keeps the scope's and the
  # association's extensions, as one that where spawns does. Their other
  # arms (a block's Array, the untyped one) stay as they are.
  KEPT = %i[select reselect].freeze

  def self.members(declaration, replacements, selected, excluding: [])
    declaration.members.grep(RBS::AST::Members::MethodDefinition).filter_map do |method|
      next if excluding.include?(method.name)
      overloads = method.overloads.map do |overload|
        annotation = overload.method_type
        original = annotation.type.return_type.to_s
        if selected.include?(method.name) || (KEPT.include?(method.name) && replacements.key?(original))
          annotation.to_s.delete_suffix(original) + replacements.fetch(original)
        else
          annotation.to_s
        end
      end
      "  def #{method.name}: #{overloads.join("\n    | ")}\n"
    end.join
  end

  def self.specialize(text, rows, models)
    return text if rows.empty?
    declarations = RBS::Parser.parse_signature(text).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
    rows.each do |row|
      target = "::#{row.fetch(:target)}"
      next unless models.any? { _1.fetch(:name) == row.fetch(:target) && _1.fetch(:collection) }
      collection = row.fetch(:interface)
      query = "#{collection}Query"
      where_chain = "#{collection}WhereChain"
      result = "(#{query} & ::#{row.fetch(:module)})"
      replacements = { "#{target}::_Query" => result, "#{target}::_WhereChain" => where_chain }
      collection_methods = members(declarations.fetch("#{target}::_Rows"), replacements, %i[where order])
      query_methods = members(declarations.fetch("#{target}::_Query"), replacements, %i[where order limit includes])
      chain_methods = members(declarations.fetch("#{target}::_WhereChain"), replacements, [:not])
      initial = "interface #{collection}\n  include #{target}::_Rows\nend\n"
      text.sub!(initial, "interface #{collection}\n#{collection_methods}end\n") or raise "Missing association interface"
      text << "interface #{query}\n#{query_methods}end\n"
      text << "interface #{where_chain}\n#{chain_methods}end\n"
      row[:refined] = true
    end
    text
  end
end

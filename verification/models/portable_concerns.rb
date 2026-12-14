# frozen_string_literal: true

require_relative "../queries/portable_named_scopes"
require_relative "portable_association_extensions"

module PortableConcerns
  STI_OVERRIDES = %w[inheritance_column inheritance_column= store_full_class_name= store_full_sti_class=
    default_scope all relation sti_name sti_class_for find_sti_class type_condition
    finder_needs_type_condition? discriminate_class_for_record instantiate].freeze

  def self.block(call, name)
    return unless call.is_a?(Prism::CallNode) && call.name == name && !call.receiver && !call.arguments
    return unless call.block.is_a?(Prism::BlockNode) && !call.block.parameters
    PortableNamedScopes.single(call.block.body)
  end

  def self.method_body(method)
    return unless method.is_a?(Prism::DefNode) && !method.receiver && !method.parameters
    return unless PortableSchema::IDENT.match?(method.name.to_s)
    PortableNamedScopes.single(method.body)
  end

  def self.contract(node)
    registration, included, class_methods, instance_method, extra = node.body&.body
    return if extra || !registration.is_a?(Prism::CallNode) || registration.slice != "extend ActiveSupport::Concern"
    scope = block(included, :included)
    return unless PortableNamedScopes.implicit_call?(scope, :scope)
    args = scope.arguments&.arguments
    return unless args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
    name = PortableSchema.literal(args.first) or return
    lambda = args.last
    return unless lambda.is_a?(Prism::LambdaNode) && !lambda.parameters
    order = PortableNamedScopes.single(lambda.body)
    return unless PortableNamedScopes.implicit_call?(order, :order)
    keys = PortableNamedScopes.keywords(order)
    return unless keys&.size == 1 && keys.values.first.is_a?(Prism::SymbolNode)
    direction = keys.values.first.unescaped
    return unless %w[asc desc].include?(direction)

    prefix = block(class_methods, :class_methods)
    return unless method_body(prefix)&.slice == "model_name.human"
    content = method_body(instance_method)
    return unless content.is_a?(Prism::InterpolatedStringNode)
    reads = content.parts.reject { _1.is_a?(Prism::StringNode) }.map do |part|
      return unless part.is_a?(Prism::EmbeddedStatementsNode)
      PortableNamedScopes.single(part.statements)
    end
    return unless reads.size == 2 && reads.first&.slice == "self.class.#{prefix.name}"
    reader = reads.last
    return unless reader.is_a?(Prism::CallNode) && !reader.receiver && !reader.arguments && !reader.block
    return unless PortableSchema::IDENT.match?(reader.name.to_s)
    { scope: name, order: keys.keys.first, direction:, prefix: prefix.name.to_s,
      instance: instance_method.name.to_s, reader: reader.name.to_s, line: class_methods.location.start_line }
  end

  def self.hosts(groups, models, name, row)
    direct = groups.filter_map do |owner, definitions|
      sites = definitions.flat_map do |_, klass|
        (klass.body&.body || []).grep(Prism::CallNode).select do |call|
          %i[include prepend extend].include?(call.name) && call.arguments&.arguments&.any? do |argument|
            argument.slice.delete_prefix("::") == name
          end
        end
      end
      return if sites.any? && !(sites.one? && include_call?(sites.first, name))
      owner if sites.any?
    end
    return if direct.empty?
    methods = %i[scope prefix instance reader].map { row.fetch(_1) }
    types = direct.to_h do |owner|
      model = models[owner] or return
      definitions = groups.fetch(owner)
      return unless definitions.one?
      statements = definitions.first.last.body.body
      calls = statements.grep(Prism::CallNode)
      return if calls.any? do |call|
        next false if include_call?(call, name)
        %i[include prepend extend].include?(call.name) ||
          (call.name == :scope && methods.include?(PortableSchema.literal(call.arguments&.arguments&.first)))
      end
      return if statements.grep(Prism::DefNode).any? { methods.include?(_1.name.to_s) || _1.name == :model_name }
      type = model.fetch(:pluck_types)[row.fetch(:reader)]
      return unless type && model.fetch(:order_columns).include?(row.fetch(:order))
      [owner, type]
    end

    known = types.dup
    inherited = {}
    loop do
      new_hosts = groups.filter_map do |owner, definitions|
        next if known.key?(owner)
        parents = definitions.map { _1.last.superclass&.slice }.uniq
        parent = parents.find { known.key?(_1) }
        next unless parent
        return unless definitions.one? && (definitions.first.last.body&.body || []).empty?
        [owner, parent]
      end
      break if new_hosts.empty?
      new_hosts.each do |owner, parent|
        inherited[owner] = parent
        known[owner] = known.fetch(parent)
      end
    end
    { direct: types.keys, inherited:, host_types: known }
  end

  def self.include_call?(call, name)
    return false unless call.name == :include && !call.receiver && !call.block
    args = call.arguments&.arguments
    args&.one? && args.first.slice.delete_prefix("::") == name
  end

  def self.inherited_queries(groups, models, installed, evidence)
    return {} unless evidence
    installed.fetch(:inherited).each_with_object({}) do |(owner, parent), queries|
      root = queries.fetch(parent, parent)
      next unless models[root]&.fetch(:sti_column)
      next unless [root, "ApplicationRecord"].all? do |ancestor|
        definitions = groups.fetch(ancestor, [])
        definitions.one? && (definitions.first.last.body&.body || []).none? do |node|
          (node.is_a?(Prism::DefNode) || node.is_a?(Prism::CallNode)) && STI_OVERRIDES.include?(node.name.to_s)
        end
      end
      queries[owner] = root
    end
  end

  def self.scan(files, model_report)
    evidence = model_report.dig(:observation, "concern")
    return [] unless evidence
    files = files.select { |path, _| path.start_with?("app/models/") }
    groups = PortableSchema.model_nodes(files, true)
    models = model_report.fetch(:models).to_h { [_1.fetch(:name), _1] }
    definitions = files.flat_map do |path, source|
      PortableSchema.parse(source).grep(Prism::ModuleNode).filter_map do |node|
        name = node.constant_path.slice
        [name, path, node] if name.match?(/\A[A-Z][a-zA-Z0-9]*\z/)
      end
    end
    definitions.group_by(&:first).filter_map do |name, entries|
      next unless entries.one? && !groups.key?(name)
      _, path, node = entries.first
      row = contract(node) or next
      next if evidence.fetch("reserved_scope_names").include?(row.fetch(:scope)) || row.fetch(:scope) == row.fetch(:prefix)
      source = files.fetch(path)
      next unless source.lines.fetch(row.fetch(:line) - 1).strip == "class_methods do"
      installed = hosts(groups, models, name, row) or next
      narrowed = inherited_queries(groups, models, installed, model_report.dig(:observation, "inherited_scope"))
      row.merge(name:, path:, sha256: Digest::SHA256.hexdigest(source), **installed,
        inherited_queries: narrowed,
        assumptions: ["Literal model hosts in the scanned source", "Standard Concern, schema and model name dispatch",
          "No later overrides or dynamically loaded hosts", "Narrowing requires ordinary single-table inheritance"])
    end
  end

  def self.render(signature, files, copies, model_report)
    rows = scan(files, model_report)
    return [signature, copies, rows] if rows.empty?
    text = signature.dup << "module ::ActiveSupport::Concern\nend\n"
    annotated = copies.dup
    interfaces = RBS::Parser.parse_signature(signature).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
    rows.each do |row|
      name = "::#{row.fetch(:name)}"
      scope, order, direction, prefix, instance, reader = row.values_at(:scope, :order, :direction, :prefix, :instance, :reader)
      types = row.fetch(:host_types).values.uniq
      reader_type = "(#{types.join(' | ')})"
      text << <<~RBS
        interface #{name}::_Record
          def #{reader}: () -> #{reader_type}
          def class: () -> #{name}::_Class
        end
        interface #{name}::_Class
          def #{prefix}: () -> top
          def model_name: () -> #{name}::_Name
        end
        interface #{name}::_Name
          def human: () -> top
        end
        interface #{name}::_Scope
          def order: (#{order}: :#{direction}) -> #{name}::_Scope
        end
        interface #{name}::_Install
          def scope: (:#{scope}, ^() [self: #{name}::_Scope] -> #{name}::_Scope) -> void
        end
        module #{name} : #{name}::_Record
          extend ::ActiveSupport::Concern
          def self.included: () { () [self: #{name}::_Install] -> void } -> void
          def self.class_methods: () { () [self: singleton(#{name}::ClassMethods)] -> void } -> void
          def #{instance}: () -> ::String
        end
        module #{name}::ClassMethods : #{name}::_Class
          def #{prefix}: () -> top
        end
      RBS
      row.fetch(:direct).each do |owner|
        text << <<~RBS
          class ::#{owner}
            include #{name}
            extend #{name}::ClassMethods
            def self.model_name: () -> #{name}::_Name
            def self.#{scope}: () -> ::#{owner}::_Query
          end
        RBS
      end
      row.fetch(:inherited).each do |owner, parent|
        text << "class ::#{owner} < ::#{parent}\n"
        root = row.fetch(:inherited_queries)[owner]
        text << "  def self.#{scope}: () -> ::#{owner}::_Query\n" if root
        text << "end\n"
        text << inherited_query_signatures(interfaces, owner, root) if root
      end
      path = row.fetch(:path)
      lines = annotated.fetch(path).lines
      lines.fetch(row.fetch(:line) - 1).sub!(/(?=\r?\n|\z)/, " # @implements #{name}::ClassMethods")
      annotated[path] = lines.join
    end
    [text, annotated, rows]
  end

  def self.inherited_query_signatures(interfaces, owner, root)
    query = "::#{owner}::_Query"
    chain = "::#{owner}::_WhereChain"
    parent_query = "::#{root}::_Query"
    parent_chain = "::#{root}::_WhereChain"
    replacements = { parent_query => query, parent_chain => chain, "::#{root}" => "::#{owner}" }
    query_methods = PortableAssociationExtensions.members(interfaces.fetch(parent_query), replacements,
      %i[where order limit includes first!])
    chain_methods = PortableAssociationExtensions.members(interfaces.fetch(parent_chain), replacements, [:not])
    "interface #{query}\n#{query_methods}end\ninterface #{chain}\n#{chain_methods}end\n"
  end

  def self.probe(signature, rows)
    row = rows.find { _1.fetch(:direct).size >= 2 }
    return { accepted: 0, rejected: 0 } unless row
    first, second = row.fetch(:direct).take(2)
    instance, scope, prefix = row.values_at(:instance, :scope, :prefix)
    ruby = <<~RUBY
      class SigfactoryConcernProbe
        def first_label(record) = record.#{instance}
        def second_label(record) = record.#{instance}
        def first_row = ::#{first}.#{scope}.first!
        def second_row = ::#{second}.#{scope}.first!
        def prefix = ::#{first}.#{prefix}
        def wrong_row = ::#{second}.#{scope}.first!
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryConcernProbe
        def first_label: (::#{first}) -> ::String
        def second_label: (::#{second}) -> ::String
        def first_row: () -> ::#{first}
        def second_row: () -> ::#{second}
        def prefix: () -> ::String
        def wrong_row: () -> ::#{first}
      end
    RBS
    child, root = row.fetch(:inherited_queries).first
    if child
      ruby << <<~RUBY
        class SigfactoryConcernProbe
          def inherited = ::#{child}.#{scope}.where.not(id: 1).order(:id).limit(1).first!
          def inherited_as_parent = ::#{child}.#{scope}
          def wrong_subclass = ::#{root}.#{scope}.first!
        end
      RUBY
      rbs << <<~RBS
        class SigfactoryConcernProbe
          def inherited: () -> ::#{child}
          def inherited_as_parent: () -> ::#{root}::_Query
          def wrong_subclass: () -> ::#{child}
        end
      RBS
    end
    observed = Portable.measure({ "app/concern_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[6, "Ruby::MethodBodyTypeMismatch"], [7, "Ruby::MethodBodyTypeMismatch"]]
    expected << [12, "Ruby::MethodBodyTypeMismatch"] if child
    raise "Unexpected concern diagnostics #{observed}" unless observed.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: child ? 6 : 4, rejected: expected.size }
  end
end

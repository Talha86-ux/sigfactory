# frozen_string_literal: true

require_relative "../queries/portable_named_scopes"
require_relative "../queries/portable_model_queries"

module PortableSingularAssociations
  def self.sort(lambda)
    return unless lambda.is_a?(Prism::LambdaNode) && !lambda.parameters
    order = PortableNamedScopes.single(lambda.body)
    return unless PortableNamedScopes.implicit_call?(order, :order)
    entries = PortableNamedScopes.keywords(order)
    return unless entries && entries.values.all? { _1.is_a?(Prism::SymbolNode) && %w[asc desc].include?(_1.unescaped) }
    entries.transform_values(&:unescaped)
  end

  def self.contract(call)
    return if call.block
    arguments = call.arguments.arguments.drop(1)
    scope = arguments.shift if arguments.first.is_a?(Prism::LambdaNode)
    order = sort(scope) if scope
    return if (scope && !order) || arguments.size > 1
    options = arguments.first
    if options
      return unless options.is_a?(Prism::KeywordHashNode) && options.elements.one?
      entry = options.elements.first
      return unless entry.is_a?(Prism::AssocNode) && entry.key.slice == "class_name:" && entry.value.is_a?(Prism::StringNode)
      class_name = entry.value.unescaped
      return unless class_name.match?(/\A[A-Z][a-zA-Z0-9]*\z/)
    end
    { class_name:, order: }
  end

  def self.enrich(files, models, schema, observation)
    return [] unless observation["singular"]
    model_files = files.select { |path, _| path.start_with?("app/models/") }
    groups = PortableSchema.model_nodes(model_files, true)
    tables = PortableSchema.tables(schema)
    models.flat_map do |owner|
      path, klass = groups.fetch(owner.fetch(:owner)).first
      calls = (klass.body&.body || []).grep(Prism::CallNode)
      owner.fetch(:associations).filter_map do |edge|
        next unless edge[:kind] == :has_one && edge[:reason] == "unsupported options"
        call = calls.find { _1.name == :has_one && _1.location.start_line == edge[:line] }
        next unless call
        options = contract(call) or next
        verified = PortableSchema.edge(owner, call, models, tables, singular: options)
        target = models.find { _1[:owner] == verified[:target] }
        next unless target
        target_name = target.fetch(:owner)
        owner_name = owner.fetch(:owner)
        next if ambiguous_target?(model_files, klass, owner_name, target_name)
        if options[:order]
          columns = target.fetch(:columns).map { _1.fetch(:name) } & PortableModelQueries.attributes(target).keys
          next unless (options.fetch(:order).keys - columns).empty?
        end
        edge.merge!(verified, **options, reason: nil)
        { owner: owner_name, path:, sha256: Digest::SHA256.hexdigest(files.fetch(path)), **edge,
          assumptions: ["Conventional constant resolution and foreign keys", "Standard association dispatch",
            "Database scope ordering with no additional order for ties"] }
      end
    end
  end

  def self.ambiguous_target?(model_files, klass, owner, target)
    return true if model_files.values.any? { _1.match?(/\b#{owner}::#{target}\b/) }
    (klass.body&.body || []).any? do |node|
      case node
      when Prism::ModuleNode, Prism::ClassNode then node.constant_path.slice == target
      when Prism::ConstantWriteNode then node.name.to_s == target
      end
    end
  end

  def self.probe(signature, rows)
    row = rows.first
    return { accepted: 0, rejected: 0 } unless row
    owner, target, reader = row.values_at(:owner, :target, :name)
    ruby = <<~RUBY
      class SigfactorySingularAssociationProbe
        def read(record) = record.#{reader}
        def present(record)
          value = record.#{reader}
          return unless value
          value.id
        end
        def required(record) = record.#{reader}
      end
    RUBY
    rbs = <<~RBS
      class SigfactorySingularAssociationProbe
        def read: (::#{owner}) -> ::#{target}?
        def present: (::#{owner}) -> top
        def required: (::#{owner}) -> ::#{target}
      end
    RBS
    diagnostics = Portable.measure({ "app/singular_association_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[8, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected has_one diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end
end

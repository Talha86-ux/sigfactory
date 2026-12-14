# frozen_string_literal: true

require_relative "../queries/portable_model_queries"
require_relative "portable_custom_attributes"

module PortableTypedIds
  OBSERVED_BY = %w[typed_id_conformance].freeze
  CODEC = "app/models/typed_id.rb"
  MARKERS = PortableCustomAttributes::REGISTRATION.merge(
    "activerecord" => {
      "lib/active_record/associations/collection_association.rb" => ["def ids_reader",
        "target.pluck(*reflection.association_primary_key)", "@association_ids ||= scope.pluck(*reflection.association_primary_key)"]
    }
  ).freeze

  def self.plan(root, cache)
    path = File.join(root, CODEC)
    return { unresolved: "no local identifier codec" } unless File.file?(path) && File.realpath(path).start_with?(root + "/")
    lock = File.binread(File.join(root, "Gemfile.lock"))
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing attribute registration sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), codec: Digest::SHA256.file(path).hexdigest, sources: }
  end

  def self.subclass?(node)
    return false unless node.is_a?(Prism::ConstantWriteNode) && node.name == :Id
    value = node.value
    value.is_a?(Prism::CallNode) && value.name == :new && value.receiver&.slice == "Class" && !value.block &&
      value.arguments&.arguments&.map(&:slice) == ["TypedId"]
  end

  def self.attribute(node, owner, owners)
    return unless node.is_a?(Prism::CallNode) && node.name == :attribute && !node.receiver && !node.block
    args = node.arguments&.arguments
    return unless args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
    type = args.last
    return unless type.is_a?(Prism::CallNode) && type.name == :type && !type.arguments && !type.block && !type.safe_navigation?
    receiver = type.receiver&.slice
    nominal = receiver == "Id" ? "#{owner}::Id" : receiver
    return unless owners.include?(nominal)
    [args.first.unescaped, nominal]
  end

  def self.bindings(files, models)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    classes = models.to_h { [_1.fetch(:owner), groups.fetch(_1.fetch(:owner)).first.last] }
    owners = classes.filter_map do |owner, klass|
      writes = (klass.body&.body || []).grep(Prism::ConstantWriteNode).select { _1.name == :Id }
      "#{owner}::Id" if writes.one? && subclass?(writes.first)
    end
    models.flat_map do |model|
      owner = model.fetch(:owner)
      statements = classes.fetch(owner).body&.body || []
      attrs = statements.filter_map { attribute(_1, owner, owners) }
      attrs.filter_map do |field, nominal|
        matching = statements.grep(Prism::CallNode).select do |call|
          %i[attribute enum serialize normalizes encrypts store attr_reader attr_accessor alias_attribute].include?(call.name) &&
            (call.arguments&.arguments || []).any? { PortableSchema.literal(_1) == field }
        end
        column = model.fetch(:columns).find { _1[:name] == field }
        overridden = statements.grep(Prism::DefNode).any? { %W[#{field} #{field}=].include?(_1.name.to_s) }
        next unless matching.one? && !overridden && column && %i[integer bigint].include?(column[:kind])
        { owner:, field:, nominal:, path: model.fetch(:path), line: matching.first.location.start_line,
          read: "::#{nominal}?", input: "(::#{nominal} | ::Integer | ::String)?" }
      end
    end
  end

  def self.collection_readers(files, models, fields)
    tables = models.to_h { [_1.fetch(:table), _1] }
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    models.flat_map do |model|
      name = model.fetch(:owner)
      node = groups.fetch(name).first.last
      statements = node.body&.body || []
      statements.grep(Prism::CallNode).filter_map do |call|
        next unless call.name == :has_many && !call.receiver && !call.block
        args = call.arguments&.arguments || []
        target = tables[PortableSchema.literal(args.first)]
        next unless target && args.first.is_a?(Prism::SymbolNode)
        next unless args.drop(1).all? do |arg|
          PortableModelQueries.order_columns(arg) ||
            (arg.is_a?(Prism::KeywordHashNode) && arg.elements.all? do |entry|
              entry.is_a?(Prism::AssocNode) &&
                ((entry.key.slice == "dependent:" && entry.value.slice == ":destroy") ||
                 (entry.key.slice == "extend:" && entry.value.is_a?(Prism::ConstantReadNode)))
            end)
        end
        next unless target.fetch(:columns).any? { _1[:name] == "#{model.fetch(:stem)}_id" }
        id = fields.find { _1[:owner] == target[:owner] && _1[:field] == "id" }
        next unless id
        method = "#{target.fetch(:stem)}_ids"
        next if statements.grep(Prism::DefNode).any? { _1.name.to_s == method }
        { owner: name, method:, nominal: id.fetch(:nominal), path: model.fetch(:path), line: call.location.start_line,
          type: "::Array[#{id.fetch(:read)}]" }
      end
    end
  end

  def self.enrich(root, cache, files, models, conformance_path)
    return { unresolved: "missing identifier codec conformance" } unless File.file?(conformance_path)
    conformance = JSON.parse(File.read(conformance_path))
    return { unresolved: conformance["unresolved"] } if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(root, cache)))
    raise "Different identifier codec evidence" unless conformance.slice("lock", "codec", "sources") == expected &&
      Digest::SHA256.hexdigest(files.fetch(CODEC)) == conformance.fetch("codec")
    application = files.select { |path, _| path.start_with?("app/", "lib/") }
    codec_definitions = PortableSchema.model_nodes(application).fetch("TypedId", [])
    return { unresolved: "identifier codec has another class declaration" } unless codec_definitions.map(&:first) == [CODEC]
    fields = bindings(files, models)
    classes = fields.map { _1.fetch(:nominal) }.uniq
    readers = collection_readers(files, models, fields)
    fields.each do |field|
      model = models.find { _1[:owner] == field.fetch(:owner) }
      column = model.fetch(:columns).find { _1[:name] == field.fetch(:field) }
      column.merge!(type: field.fetch(:read), input_type: field.fetch(:input), reason: nil)
    end
    { observation: conformance, fields:, classes:, readers:,
      assumptions: ["the identifier codec source matches the checked implementation",
        "integer storage and conventional association primary keys", "constructed identifier values use integer payloads",
        "no later attribute or association override"] }
  end

  def self.probe(signature, report)
    fields = report.fetch(:fields, [])
    foreign = fields.find { _1[:owner] != _1[:nominal].delete_suffix("::Id") }
    return { accepted: 0, rejected: 0 } unless foreign
    target, key, expected = foreign.values_at(:owner, :field, :nominal)
    other = report.fetch(:classes).find { _1 != expected }
    return { accepted: 0, rejected: 0 } unless other
    ruby = <<~RUBY
      class SigfactoryTypedIdProbe
        def direct = ::#{target}.find_by!(#{key}: ::#{expected}[7])
        def batch = ::#{target}.where(#{key}: [::#{expected}[7]]).pluck(:#{key})
        def invalid = ::#{target}.where(#{key}: ::#{other}[7])
        def invalid_batch = ::#{target}.where(#{key}: [::#{other}[7]])
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryTypedIdProbe
        def direct: () -> ::#{target}
        def batch: () -> ::Array[::#{expected}?]
        def invalid: () -> ::#{target}::_Query
        def invalid_batch: () -> ::#{target}::_Query
      end
    RBS
    diagnostics = Portable.measure({ "app/typed_id_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    # where also takes a SQL fragment, so a wrong id matches no overload.
    expected_errors = [4, 5].map { [_1, "Ruby::UnresolvedOverloading"] }
    raise "Unexpected identifier diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected_errors
    { accepted: 2, rejected: expected_errors.size }
  end

  def self.signatures(report)
    return "" unless report.fetch(:classes, []).any?
    rbs = +<<~RBS
      class ::TypedId[Value]
        def self.[]: [A] (A) -> ::TypedId[A]
        def initialize: (Value) -> void
        def value: () -> Value
        def self.type: () -> ::TypedId::Type
        class Type < ::ActiveModel::Type::Value
          def initialize: (singleton(::TypedId)) -> void
          def id_class: () -> singleton(::TypedId)
          def type: () -> :integer
          def cast: (::TypedId[::Integer] | ::Integer | ::String | nil) -> ::TypedId[::Integer]?
          def serialize: (::TypedId[::Integer] | ::Integer | ::String | nil) -> ::Integer?
          def deserialize: (::Integer | ::String | nil) -> ::TypedId[::Integer]?
        end
      end
    RBS
    report.fetch(:classes).each do |name|
      rbs << "class ::#{name} < ::TypedId[::Integer]\n  def self.[]: (::Integer) -> instance\nend\n"
    end
    report.fetch(:readers).group_by { _1.fetch(:owner) }.each do |name, readers|
      rbs << "class ::#{name}\n"
      readers.each { rbs << "  def #{_1.fetch(:method)}: () -> #{_1.fetch(:type)}\n" }
      rbs << "end\n"
    end
    rbs
  end
end

if $PROGRAM_NAME == __FILE__
  root, cache = ARGV
  puts JSON.pretty_generate(PortableTypedIds.plan(File.realpath(root), cache))
end

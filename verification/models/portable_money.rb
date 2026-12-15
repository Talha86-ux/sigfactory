# frozen_string_literal: true

require_relative "../dependencies/locked_files"
require_relative "portable_schema"
require_relative "portable_custom_attributes"

module PortableMoney
  OBSERVED_BY = %w[money_conformance].freeze
  CODEC = "app/models/money.rb"
  MARKERS = PortableCustomAttributes::REGISTRATION.merge(
    "activerecord" => {
      "lib/active_record/relation/calculations.rb" => ["def sum(initial_value_or_column = 0, &block)",
        "result = group_values.any? ? Hash.new : 0", "result = group_values.any? ? Hash.new : nil",
        "type.deserialize(value || 0)", "type.deserialize(value)", "type_cast_calculated_value(result.cast_values.first, operation, type)"]
    }
  ).freeze
  AGGREGATE_TYPES = { "sum" => "(::Money | 0)", "minimum" => "::Money?", "maximum" => "::Money?" }.freeze

  def self.plan(root, cache)
    path = File.join(root, CODEC)
    return { unresolved: "no local money codec" } unless File.file?(path) && File.realpath(path).start_with?(root + "/")
    lock = File.binread(File.join(root, "Gemfile.lock"))
    sources = LockedFiles.evidence(lock, cache, files: MARKERS)
    return { unresolved: "missing money aggregate sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), codec: Digest::SHA256.file(path).hexdigest, sources: }
  end

  def self.attribute(call)
    return unless call.name == :attribute && !call.receiver && !call.block
    args = call.arguments&.arguments
    return unless args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
    type = args.last
    return unless type.is_a?(Prism::CallNode) && type.name == :new && type.receiver&.slice == "Money::Type" &&
      !type.arguments && !type.block && !type.safe_navigation?
    args.first.unescaped
  end

  def self.bindings(files, models)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    models.flat_map do |model|
      owner = model.fetch(:owner)
      node = groups.fetch(owner).first.last
      statements = node.body&.body || []
      calls = statements.grep(Prism::CallNode)
      calls.filter_map do |call|
        name = attribute(call) or next
        matching = calls.select do |other|
          %i[attribute enum serialize normalizes encrypts store attr_reader attr_accessor alias_attribute].include?(other.name) &&
            (other.arguments&.arguments || []).any? { PortableSchema.literal(_1) == name }
        end
        column = model.fetch(:columns).find { _1[:name] == name }
        overridden = statements.grep(Prism::DefNode).any? { %W[#{name} #{name}=].include?(_1.name.to_s) }
        next unless matching.one? && !overridden && column && %i[integer bigint].include?(column[:kind])
        { owner:, field: name, path: model.fetch(:path), line: call.location.start_line,
          read: "::Money?", input: "(::Money | ::Integer)?" }
      end
    end
  end

  def self.enrich(root, cache, files, models, conformance_path)
    return { unresolved: "missing money conformance" } unless File.file?(conformance_path)
    conformance = JSON.parse(File.read(conformance_path))
    return { unresolved: conformance["unresolved"] } if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(root, cache)))
    raise "Different money codec evidence" unless conformance.slice("lock", "codec", "sources") == expected &&
      Digest::SHA256.hexdigest(files.fetch(CODEC)) == conformance.fetch("codec")
    application = files.select { |path, _| path.start_with?("app/", "lib/") }
    codecs = PortableSchema.model_nodes(application).fetch("Money", [])
    return { unresolved: "money codec has another class declaration" } unless codecs.map(&:first) == [CODEC]
    fields = bindings(files, models)
    fields.each do |field|
      model = models.find { _1[:owner] == field.fetch(:owner) }
      column = model.fetch(:columns).find { _1[:name] == field.fetch(:field) }
      column.merge!(type: field.fetch(:read), input_type: field.fetch(:input), reason: nil, codec: :money)
    end
    { observation: conformance, fields:, assumptions: ["checked money codec with integer payloads",
      "standard ungrouped calculations and attribute dispatch"] }
  end

  def self.probe(signature, report)
    row = report.fetch(:fields, []).first
    return { accepted: 0, rejected: 0 } unless row
    owner, column = row.values_at(:owner, :field)
    ruby = <<~RUBY
      class SigfactoryMoneyProbe
        def convert = ::#{owner}.create!(#{column}: 42)
        def total = ::#{owner}.where(#{column}: nil).sum(:#{column})
        def plucked = ::#{owner}.where(#{column}: nil).pluck(:#{column})
        def wrong_total = ::#{owner}.where(#{column}: nil).sum(:#{column})
        def wrong_input = ::#{owner}.create!(#{column}: "42")
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryMoneyProbe
        def convert: () -> ::#{owner}
        def total: () -> (::Money | 0)
        def plucked: () -> ::Array[::Money?]
        def wrong_total: () -> ::Money
        def wrong_input: () -> ::#{owner}
      end
    RBS
    diagnostics = Portable.measure({ "app/money_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[5, "Ruby::MethodBodyTypeMismatch"], [6, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected money diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 3, rejected: expected.size }
  end

  def self.signatures(report)
    return "" unless report.fetch(:fields, []).any?
    <<~RBS
      class ::Money
        def initialize: (::Integer) -> void
        def cents: () -> ::Integer
        def +: (::Money) -> ::Money
        def ==: (::Object) -> bool

        class Type < ::ActiveModel::Type::Value
          def type: () -> :integer
          def cast: (::Money | ::Integer | ::String | nil) -> ::Money?
          def serialize: (::Money | ::Integer | ::String | nil) -> ::Integer?
          def deserialize: (::Integer | ::String | nil) -> ::Money?
        end
      end
    RBS
  end
end

if $PROGRAM_NAME == __FILE__
  root, cache = ARGV
  puts JSON.pretty_generate(PortableMoney.plan(File.realpath(root), cache))
end

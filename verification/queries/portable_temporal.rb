# frozen_string_literal: true

# Recover datetime readers from standard SQLite or Postgres storage and
# verified Rails codecs.
require "digest"
require "json"
require_relative "../web/portable_parameters"

module PortableTemporal
  TYPE = "(::Time | ::ActiveSupport::TimeWithZone | nil)"
  # Postgres stores infinity and -infinity in a timestamp, and its type casts
  # them to Float before Active Record's codec sees them.
  POSTGRES_TYPE = "(::Time | ::ActiveSupport::TimeWithZone | ::Float | nil)"
  # The conformance reads a timestamp column of Postgres with and without time
  # zone awareness, so it runs the methods of both marker sets; on an app
  # with no pg in its bundle it runs nothing.
  OBSERVED_BY = %w[temporal_postgres_conformance].freeze
  MARKERS = {
    "activemodel" => { "lib/active_model/type/date_time.rb" => ["def cast_value(value)",
      "fast_string_to_time(value) || fallback_string_to_time(value)"] },
    "activerecord" => { "lib/active_record/attribute_methods/time_zone_conversion.rb" => ["def deserialize(value)",
      "convert_time_to_time_zone(super)"] },
    "activesupport" => { "lib/active_support/time_with_zone.rb" => ["def to_i", "utc.to_i"] }
  }.freeze
  POSTGRES_MARKERS = { "activerecord" => {
    "lib/active_record/connection_adapters/postgresql/oid/date_time.rb" => ["class DateTime < Type::DateTime # :nodoc:",
      "def cast_value(value)", 'when "infinity" then ::Float::INFINITY', 'when "-infinity" then -::Float::INFINITY', "super"],
    "lib/active_record/attribute_methods/time_zone_conversion.rb" => ["def deserialize(value)", "convert_time_to_time_zone(super)"]
  } }.freeze
  OBSERVATIONS = %w[plain zoned stored_nil unset_required same_epoch].freeze
  POSTGRES_OBSERVATIONS = (OBSERVATIONS + %w[infinity negative_infinity]).freeze
  DRIVERS = { "sqlite3" => "sqlite3", "pg" => "postgresql", "mysql2" => "mysql2", "trilogy" => "trilogy" }.freeze

  # The adapter of the app and the text it comes from: what its database.yml
  # names, or, where the app commits none (CodeTriage commits only its CI's),
  # the one database driver its lock holds.
  def self.adapter(root)
    path = File.join(root, "config/database.yml")
    if File.file?(path)
      return unless File.realpath(path).start_with?(root + "/")
      database = File.binread(path)
      adapters = database.lines.grep(/^\s*adapter:/).map { _1.strip.delete_prefix("adapter:").strip }.uniq
      return adapters.one? ? [adapters.first, database] : nil
    end
    lock = File.binread(File.join(root, "Gemfile.lock"))
    drivers = DRIVERS.keys.select { lock.match?(/^    #{Regexp.escape(_1)} \(/) }
    [DRIVERS.fetch(drivers.first), lock] if drivers.one?
  end

  # The Postgres sources the conformance checks it loaded.
  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: POSTGRES_MARKERS)
    return { unresolved: "missing matching Postgres datetime sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources: }
  end

  def self.enrich(root, models, observation, cache = nil, postgres_path = nil)
    adapter, database = adapter(root)
    return { unresolved: "no database configuration" } unless adapter
    case adapter
    when "sqlite3"
      return { unresolved: "no verified datetime behavior" } unless observation["datetime"] &&
        observation["datetime_observation"] == OBSERVATIONS.to_h { [_1, true] }
      type = TYPE
      storage = "Standard SQLite datetime storage"
    when "postgresql"
      return { unresolved: "no verified datetime behavior" } unless observation["datetime"]
      return { unresolved: "no Postgres datetime conformance" } unless postgres_path && File.file?(postgres_path)
      conformance = JSON.parse(File.binread(postgres_path))
      return { unresolved: conformance["unresolved"] } if conformance["unresolved"]
      expected = JSON.parse(JSON.generate(plan(File.binread(File.join(root, "Gemfile.lock")), cache)))
      raise "Different Postgres datetime sources" unless conformance.slice("lock", "sources") == expected
      raise "Different Postgres datetime conformance" unless conformance.fetch("observation") == POSTGRES_OBSERVATIONS.to_h { [_1, true] }
      type = POSTGRES_TYPE
      storage = "Standard Postgres timestamp storage"
    else
      return { unresolved: "no datetime contract for #{adapter}" }
    end
    fields = models.flat_map do |model|
      model.fetch(:columns).filter_map do |column|
        next unless column[:datetime_literal] && column[:reason] == "unsupported storage"
        column.merge!(type:, reason: nil, codec: :datetime)
        { owner: model.fetch(:owner), name: column.fetch(:name), line: column.fetch(:line), required: column.fetch(:required) }
      end
    end
    { fields:, adapter:, type:, database_sha256: Digest::SHA256.hexdigest(database), assumptions: [storage,
      "Ordinary Rails datetime readers and supported assignments", "No untyped writes or custom codecs"] }
  end

  def self.signatures(report)
    return "" if report.fetch(:fields, []).empty?
    <<~RBS
      module ::ActiveSupport
      end
      class ::ActiveSupport::TimeWithZone
        def to_i: () -> ::Integer
      end
    RBS
  end


  def self.probe(signature, report)
    field = report.fetch(:fields, []).first
    return { accepted: 0, rejected: 0 } unless field
    owner = "::#{field.fetch(:owner)}"
    reader = field.fetch(:name)
    ruby = <<~RUBY
      class SigfactoryTemporalProbe
        def epoch(row)
          time = row.#{reader}
          time&.to_i
        end
        def wrong_type(row) = row.#{reader}
        def missing_guard(row) = row.#{reader}
      end
    RUBY
    rbs = <<~RBS
      class ::SigfactoryTemporalProbe
        def epoch: (#{owner}) -> ::Integer?
        def wrong_type: (#{owner}) -> ::String?
        def missing_guard: (#{owner}) -> (::Time | ::ActiveSupport::TimeWithZone)
      end
    RBS
    diagnostics = Portable.measure({ "app/temporal_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    expected = [[6, "Ruby::MethodBodyTypeMismatch"], [7, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected datetime diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 1, rejected: expected.size }
  end
end

if $PROGRAM_NAME == __FILE__
  puts JSON.pretty_generate(PortableTemporal.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))
end

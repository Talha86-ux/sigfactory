# frozen_string_literal: true

# Recover datetime readers from standard SQLite storage and verified Rails codecs.
module PortableTemporal
  TYPE = "(::Time | ::ActiveSupport::TimeWithZone | nil)"
  MARKERS = {
    "activemodel" => { "lib/active_model/type/date_time.rb" => ["def cast_value(value)",
      "fast_string_to_time(value) || fallback_string_to_time(value)"] },
    "activerecord" => { "lib/active_record/attribute_methods/time_zone_conversion.rb" => ["def deserialize(value)",
      "convert_time_to_time_zone(super)"] },
    "activesupport" => { "lib/active_support/time_with_zone.rb" => ["def to_i", "utc.to_i"] }
  }.freeze
  OBSERVATIONS = %w[plain zoned stored_nil unset_required same_epoch].freeze

  def self.enrich(root, models, observation)
    return { unresolved: "no verified datetime behavior" } unless observation["datetime"] &&
      observation["datetime_observation"] == OBSERVATIONS.to_h { [_1, true] }
    path = File.join(root, "config/database.yml")
    return { unresolved: "no database configuration" } unless File.file?(path) && File.realpath(path).start_with?(root + "/")
    database = File.binread(path)
    adapters = database.lines.grep(/^\s*adapter:/).map(&:strip).uniq
    return { unresolved: "no conventional SQLite configuration" } unless adapters == ["adapter: sqlite3"]
    fields = models.flat_map do |model|
      model.fetch(:columns).filter_map do |column|
        next unless column[:datetime_literal] && column[:reason] == "unsupported storage"
        column.merge!(type: TYPE, reason: nil, codec: :datetime)
        { owner: model.fetch(:owner), name: column.fetch(:name), line: column.fetch(:line), required: column.fetch(:required) }
      end
    end
    { fields:, database_sha256: Digest::SHA256.hexdigest(database), assumptions: ["Standard SQLite datetime storage",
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
      class RailscanTemporalProbe
        def epoch(row)
          time = row.#{reader}
          time&.to_i
        end
        def wrong_type(row) = row.#{reader}
        def missing_guard(row) = row.#{reader}
      end
    RUBY
    rbs = <<~RBS
      class ::RailscanTemporalProbe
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

# frozen_string_literal: true

require "rbs"
require_relative "../../../contract"

# The contract of a datetime column on SQLite: a reader of a column that
# the schema declares as a datetime gives a Time, or a TimeWithZone where
# the model is zone aware, or nil, and keeps the epoch that was stored.
# README.md beside this file says what it stands on.
#
# It runs before the schema render: it gives the column the type in
# place of none, which the scan left for a storage it does not decode.
# The codec it gives the column (`codec: :datetime`) is what the column
# writers and the model queries read for what the column takes.
#
# Boundary: this file reads the scan's columns and which database the
# application names. It loads no gem and no file of the application.

module Contracts
  class SqliteDatetimes < Contract
    about "A datetime column of a SQLite application reads as a Time, a TimeWithZone, or nil, with the epoch that was stored."
    after "money"

    stands_on "activemodel",
      "lib/active_model/type/date_time.rb" => [
        "ActiveModel::Type::DateTime#cast_value: def cast_value(value)",
        "ActiveModel::Type::DateTime#cast_value: fast_string_to_time(value) || fallback_string_to_time(value)"
      ]
    stands_on "activerecord",
      "lib/active_record/attribute_methods/time_zone_conversion.rb" => [
        "ActiveRecord::AttributeMethods::TimeZoneConversion::TimeZoneConverter#deserialize: def deserialize(value)",
        "ActiveRecord::AttributeMethods::TimeZoneConversion::TimeZoneConverter#deserialize: convert_time_to_time_zone(super)"
      ]
    stands_on "activesupport",
      "lib/active_support/time_with_zone.rb" => [
        "ActiveSupport::TimeWithZone#to_i: def to_i",
        "ActiveSupport::TimeWithZone#to_i: utc.to_i"
      ]
    at_run_time "time_zone_aware_attributes",
      free: "the reader's type is the union of what a model that is zone aware and one that is not read"
    at_run_time "Time.zone", free: "a zone changes the zone of a TimeWithZone, not its class or its epoch"
    observed_by "sqlite_datetimes_conformance"
    assumes "standard SQLite datetime storage", "ordinary Rails datetime readers and supported assignments",
      "no untyped writes or custom codecs"

    TYPE = "(::Time | ::ActiveSupport::TimeWithZone | nil)"

    # Which database the application names: what its database.yml names,
    # or, where it commits none, the one database driver its lock holds.
    DATABASE = "config/database.yml"
    LOCK = "Gemfile.lock"
    DRIVERS = { "sqlite3" => "sqlite3", "pg" => "postgresql", "mysql2" => "mysql2", "trilogy" => "trilogy" }.freeze
    ADAPTERS = ->(text) { text.lines.grep(/^\s*adapter:/).map { _1.strip.delete_prefix("adapter:").strip }.uniq }
    LOCKED_DRIVERS = ->(text) { DRIVERS.keys.select { text.match?(/^    #{Regexp.escape(_1)} \(/) } }
    asks(DATABASE, &ADAPTERS)
    asks(LOCK, &LOCKED_DRIVERS)

    # The adapter, or nil where the application names none or several.
    def self.adapter(asked)
      named = asked[DATABASE] ? asked[DATABASE] : asked[LOCK]&.then { |drivers| drivers.map { DRIVERS.fetch(_1) } }
      named.first if named&.one?
    end

    def self.write(page)
      adapter = adapter(page.asked) or page.stop("no database configuration")
      return unless adapter == "sqlite3"
      give_datetimes(page, TYPE)
    end

    # Gives each datetime column that the scan left for its storage the
    # type, and declares the epoch of a TimeWithZone.
    def self.give_datetimes(page, type)
      columns = page.models.flat_map { |model| model.columns.map { [model, _1] } }.select do |_, column|
        column[:datetime_literal] && column.left == "unsupported storage"
      end
      return if columns.empty?
      page.observed
      fields = columns.map do |model, column|
        column.gives(type, codec: :datetime)
        { owner: model.name, name: column.name, line: column[:line], required: column[:required] }
      end
      page.add(<<~RBS)
        module ::ActiveSupport
        end
        class ::ActiveSupport::TimeWithZone
          def to_i: () -> ::Integer
        end
      RBS
      page.note(fields:, type:)
    end

    def self.examples(probe, report)
      field = report.fetch("fields").first
      owner = "::#{field.fetch('owner')}"
      reader = field.fetch("name")
      probe.accepts "row.#{reader}&.to_i", row: owner, as: "::Integer?"
      probe.refuses "row.#{reader}", row: owner, as: "::String?"
      probe.refuses "row.#{reader}", row: owner, as: "::Time | ::ActiveSupport::TimeWithZone"
    end

    def self.certify(lean, report, signatures)
      hold_readers(report, signatures, TYPE)
      epoch = stored_epoch(report.fetch("observations"))
      [false, true].each do |zoned|
        lean.state "(decodeDateTime (some #{epoch}) #{zoned}).map epochSeconds = some #{epoch}",
          by: "datetime_retains_epoch (some #{epoch}) #{zoned}",
          about: "A stored time reads back with the epoch that was stored, #{zoned ? 'with' : 'without'} a zone."
        lean.state "decodeDateTime none #{zoned} = none", by: Lean::DECIDED, about: "Nothing stored reads as nil."
      end
    end

    # Each written reader gives the type the report noted, and a
    # TimeWithZone has its epoch.
    def self.hold_readers(report, signatures, type)
      expected = RBS::Parser.parse_type(type).to_s
      raise "Changed datetime type" unless report.fetch("type") == type
      report.fetch("fields").each do |field|
        owner, name = field.values_at("owner", "name")
        raise "Changed datetime reader #{owner}##{name}" unless signatures.returns(owner, name) == expected
      end
      raise "Changed epoch type" unless signatures.returns("ActiveSupport::TimeWithZone", "to_i") == "::Integer"
    end

    # The epoch that the conformance stored and read back, with a zone and
    # without one, and the classes it read.
    def self.stored_epoch(seen)
      stored = seen.fetch("stored")
      raise "Changed datetime observation" unless stored.is_a?(Integer) && seen.values_at("plain_epoch", "zoned_epoch") == [stored, stored] &&
        seen.values_at("plain", "zoned") == ["Time", "ActiveSupport::TimeWithZone"] && seen.fetch("stored_nil") && seen.fetch("unset_required")
      stored
    end
  end
end

# frozen_string_literal: true

require_relative "../../../contract"
require_relative "../sqlite_datetimes/sqlite_datetimes"

# The contract of a timestamp column on Postgres: a reader of a column
# that the schema declares as a datetime gives a Time, a TimeWithZone, a
# Float for infinity and -infinity, which Postgres keeps in a timestamp,
# or nil. README.md beside this file says what it stands on.
#
# It runs before the schema render, after the SQLite datetimes, and
# writes in an application whose database is Postgres, where those do
# not. It gives the column the type in place of none, and the codec
# (`codec: :datetime`) that the column writers and the model queries
# read.
#
# Boundary: this file reads the scan's columns and which database the
# application names. It loads no gem and no file of the application; its
# conformance runs the target's own Active Record on the run's Postgres
# server.

module Contracts
  class PostgresTimestamps < Contract
    about "A timestamp column of a Postgres application reads as a Time, a TimeWithZone, a Float for an infinity, or nil."
    after "sqlite_datetimes"

    stands_on "activemodel",
      "lib/active_model/type/date_time.rb" => [
        "ActiveModel::Type::DateTime#cast_value: def cast_value(value)",
        "ActiveModel::Type::DateTime#cast_value: fast_string_to_time(value) || fallback_string_to_time(value)"
      ]
    stands_on "activerecord",
      "lib/active_record/attribute_methods/time_zone_conversion.rb" => [
        "ActiveRecord::AttributeMethods::TimeZoneConversion::TimeZoneConverter#deserialize: def deserialize(value)",
        "ActiveRecord::AttributeMethods::TimeZoneConversion::TimeZoneConverter#deserialize: convert_time_to_time_zone(super)"
      ],
      "lib/active_record/connection_adapters/postgresql/oid/date_time.rb" => [
        "ActiveRecord::ConnectionAdapters::PostgreSQL::OID::DateTime#cast_value: def cast_value(value)",
        'ActiveRecord::ConnectionAdapters::PostgreSQL::OID::DateTime#cast_value: when "infinity" then ::Float::INFINITY',
        'ActiveRecord::ConnectionAdapters::PostgreSQL::OID::DateTime#cast_value: when "-infinity" then -::Float::INFINITY',
        "ActiveRecord::ConnectionAdapters::PostgreSQL::OID::DateTime#cast_value: super"
      ]
    stands_on "activesupport",
      "lib/active_support/time_with_zone.rb" => [
        "ActiveSupport::TimeWithZone#to_i: def to_i",
        "ActiveSupport::TimeWithZone#to_i: utc.to_i"
      ]
    at_run_time "time_zone_aware_attributes",
      free: "the reader's type is the union of what a model that is zone aware and one that is not read"
    at_run_time "Time.zone", free: "a zone changes the zone of a TimeWithZone, not its class or its epoch"
    observed_by "postgres_timestamps_conformance", on: :target
    assumes "standard Postgres timestamp storage", "ordinary Rails datetime readers and supported assignments",
      "no untyped writes or custom codecs"

    TYPE = "(::Time | ::ActiveSupport::TimeWithZone | ::Float | nil)"
    asks(SqliteDatetimes::DATABASE, &SqliteDatetimes::ADAPTERS)
    asks(SqliteDatetimes::LOCK, &SqliteDatetimes::LOCKED_DRIVERS)

    def self.write(page)
      adapter = SqliteDatetimes.adapter(page.asked) or page.stop("no database configuration")
      return unless adapter == "postgresql"
      SqliteDatetimes.give_datetimes(page, TYPE)
    end

    def self.examples(probe, report) = SqliteDatetimes.examples(probe, report)

    def self.certify(lean, report, signatures)
      SqliteDatetimes.hold_readers(report, signatures, TYPE)
      seen = report.fetch("observations")
      epoch = SqliteDatetimes.stored_epoch(seen)
      raise "Changed infinity observation" unless seen.values_at("infinity", "negative_infinity") == [["Float", "Infinity"], ["Float", "-Infinity"]]
      [false, true].each do |zoned|
        lean.state "decodePostgresDateTime (some (.finite #{epoch})) #{zoned} = (decodeDateTime (some #{epoch}) #{zoned}).map .time",
          by: "postgres_finite_datetime_is_rails_datetime (some #{epoch}) #{zoned}",
          about: "A finite timestamp reads as any datetime column does."
        lean.state "(decodeDateTime (some #{epoch}) #{zoned}).map epochSeconds = some #{epoch}",
          by: "datetime_retains_epoch (some #{epoch}) #{zoned}", about: "It keeps the epoch that was stored."
        lean.state "decodePostgresDateTime (some .infinity) #{zoned} = some (.float true)", by: "postgres_infinity_is_float #{zoned}",
          about: "infinity reads as a Float."
        lean.state "decodePostgresDateTime (some .negativeInfinity) #{zoned} = some (.float false)",
          by: "postgres_negative_infinity_is_float #{zoned}", about: "-infinity reads as a Float."
      end
    end
  end
end

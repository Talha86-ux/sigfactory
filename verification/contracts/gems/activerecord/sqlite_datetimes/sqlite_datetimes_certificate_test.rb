# frozen_string_literal: true

# Lean holds the epoch that the conformances stored and read back to the
# model of the decoding, with a zone and without one, and on Postgres
# each infinity to a Float. The writer stops when a reader is not the
# type it noted, or when the conformance read another epoch or class.

require "minitest/autorun"
require_relative "../../../contract_case"

class SqliteDatetimesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SQLITE = "(::Time | ::ActiveSupport::TimeWithZone | nil)"
  POSTGRES = "(::Time | ::ActiveSupport::TimeWithZone | ::Float | nil)"

  def report(type, fields = [%w[Visit seen_at]], **seen)
    { "type" => type, "fields" => fields.map { |owner, name| { "owner" => owner, "name" => name } },
      "observations" => { "stored" => 1_657_271_411, "plain" => "Time", "zoned" => "ActiveSupport::TimeWithZone",
        "plain_epoch" => 1_657_271_411, "zoned_epoch" => 1_657_271_411, "stored_nil" => true, "unset_required" => true,
        "infinity" => ["Float", "Infinity"], "negative_infinity" => ["Float", "-Infinity"] }.merge(seen.transform_keys(&:to_s)) }
  end

  def signatures(type, fields = [%w[Visit seen_at]])
    text = +"class ::ActiveSupport::TimeWithZone\n  def to_i: () -> ::Integer\nend\n"
    fields.each { |owner, name| text << "class ::#{owner}\n  def #{name}: () -> #{type}\nend\n" }
    text
  end

  def test_lean_holds_the_epoch_on_sqlite_and_postgres
    [["sqlite_datetimes", SQLITE], ["postgres_timestamps", POSTGRES]].each do |name, type|
      held, printed = certified(name, report: report(type), signatures: signatures(type))
      assert held, printed
    end
  end

  def test_many_datetime_columns_certify
    fields = (1..MANY).map { ["Visit", "seen_#{_1}_at"] }
    held, printed = certified("sqlite_datetimes", report: report(SQLITE, fields), signatures: signatures(SQLITE, fields))
    assert held, printed
  end

  def test_another_reader_or_observation_stops_the_writer
    assert_raises(RuntimeError) { certified("sqlite_datetimes", report: report(SQLITE), signatures: signatures("::Time?")) }
    assert_raises(RuntimeError) { certified("sqlite_datetimes", report: report(SQLITE, zoned_epoch: 1), signatures: signatures(SQLITE)) }
    assert_raises(RuntimeError) { certified("postgres_timestamps", report: report(POSTGRES, infinity: ["Time", "x"]), signatures: signatures(POSTGRES)) }
  end
end

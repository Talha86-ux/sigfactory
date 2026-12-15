# frozen_string_literal: true

# What the contracts say of a made-up model with a datetime column: on
# SQLite the reader is a Time, a TimeWithZone, or nil, on Postgres it is
# a Float too, each contract writes only for its own database, and
# neither says anything where the application names no database.

require "minitest/autorun"
require "tmpdir"
require_relative "../../../contract_case"
require_relative "sqlite_datetimes"
require_relative "../../../../models/portable_scanned_model"

class SqliteDatetimesTest < Minitest::Test
  include Contracts::ContractCase

  SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.0].define(version: 1) do
      create_table "visits", force: :cascade do |t|
        t.datetime "seen_at"
        t.datetime "left_at", null: false
      end
    end
  RUBY
  FILES = {
    "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n",
    "app/models/visit.rb" => "class Visit < ApplicationRecord\nend\n"
  }.freeze
  SEEN = { stored: 1_657_271_411, plain: "Time", zoned: "ActiveSupport::TimeWithZone", plain_epoch: 1_657_271_411,
    zoned_epoch: 1_657_271_411, stored_nil: true, unset_required: true }.freeze

  def run_on(name, database: nil, lock: nil, seen: SEEN)
    models = PortableScannedModel.all(PortableSchema.scan(FILES, SCHEMA).fetch(:models), FILES, SCHEMA)
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config/database.yml"), database) if database
      File.write(File.join(root, "Gemfile.lock"), lock) if lock
      text, report = written(name, files: FILES, root:, models:, sources: {}, seen:)
      [text, report, models.first]
    end
  end

  def sqlite = "test:\n  adapter: sqlite3\n"
  def postgres = "test:\n  adapter: postgresql\n"

  def test_a_datetime_column_of_sqlite_is_a_time
    text, report, visit = run_on("sqlite_datetimes", database: sqlite)
    assert_equal [%w[Visit seen_at], %w[Visit left_at]], report.fetch(:fields).map { _1.values_at(:owner, :name) }
    assert_equal [Contracts::SqliteDatetimes::TYPE, :datetime], visit.column("seen_at").then { [_1.type, _1[:codec]] }
    assert_includes text, "class ::ActiveSupport::TimeWithZone\n  def to_i: () -> ::Integer\nend\n"
  end

  def test_a_timestamp_column_of_postgres_is_a_float_too
    _, report, visit = run_on("postgres_timestamps", lock: "GEM\n  specs:\n    pg (1.6.3)\n")
    assert_equal "(::Time | ::ActiveSupport::TimeWithZone | ::Float | nil)", report.fetch(:type)
    assert_equal report.fetch(:type), visit.column("left_at").type
  end

  def test_each_writes_only_for_its_own_database
    [["sqlite_datetimes", postgres], ["postgres_timestamps", sqlite]].each do |name, database|
      text, report, visit = run_on(name, database:)
      assert_equal "", text
      assert_empty report.fetch(:fields, [])
      assert_nil visit.column("seen_at").type
    end
  end

  def test_nothing_is_said_without_one_database_or_the_conformance
    [run_on("sqlite_datetimes"), run_on("sqlite_datetimes", database: "a:\n  adapter: sqlite3\nb:\n  adapter: postgresql\n"),
      run_on("sqlite_datetimes", database: sqlite, seen: nil)].each do |text, report, visit|
      assert_equal "", text
      assert report.key?(:unresolved)
      assert_nil visit.column("seen_at").type
    end
  end
end

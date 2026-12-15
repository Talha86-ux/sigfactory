# frozen_string_literal: true

# Runs the bundle's own Active Record on a datetime column of its own, in
# a SQLite database in memory: a model that is not zone aware reads a
# Time, one that is reads a TimeWithZone, both read nil where nothing is
# stored and on a new record, and both give back the epoch that was
# stored. It hands the contract the epoch and the classes it read.

require_relative "../../../conformance"

Contracts::Conformance.run("sqlite_datetimes", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_datetimes) do |t|
    t.datetime :observed_at
    t.datetime :required_at, null: false
  end
  plain = Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_datetimes" }
  zoned = Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_datetimes" }
  Object.const_set(:SigfactoryPlainDatetime, plain)
  Object.const_set(:SigfactoryZonedDatetime, zoned)
  plain.time_zone_aware_attributes = false
  zoned.time_zone_aware_attributes = true
  zoned.time_zone_aware_types = [:datetime]
  stamp = Time.utc(2022, 7, 8, 9, 10, 11)
  Time.use_zone("Tokyo") do
    saved = plain.create!(observed_at: stamp, required_at: stamp)
    absent = plain.create!(required_at: stamp)
    without_zone = check.observing { plain.find(saved.id).observed_at }
    with_zone = check.observing { zoned.find(saved.id).observed_at }
    stored_nil = plain.find(absent.id).observed_at.nil? && zoned.find(absent.id).observed_at.nil?
    unset_required = plain.new.required_at.nil? && zoned.new.required_at.nil?
    check.holds("a model reads a Time, and a zone aware one a TimeWithZone") do
      without_zone.instance_of?(Time) && with_zone.instance_of?(ActiveSupport::TimeWithZone)
    end
    check.holds("both read the epoch that was stored") { without_zone.to_i == stamp.to_i && with_zone.to_i == stamp.to_i }
    check.holds("both read nil where nothing is stored, and on a new record") { stored_nil && unset_required }
    check.saw(stored: stamp.to_i, plain: without_zone.class.name, zoned: with_zone.class.name,
      plain_epoch: without_zone.to_i, zoned_epoch: with_zone.to_i, stored_nil:, unset_required:)
  end
end

# frozen_string_literal: true

# Runs the target's own Active Record on a timestamp column of its own, on
# the Postgres server that the run names: a model that is not zone aware
# reads a Time, one that is reads a TimeWithZone, both read nil where
# nothing is stored and on a new record, both give back the epoch that
# was stored, and both read infinity and -infinity as a Float, which the
# Postgres type casts before Active Record's own codec sees a time. It
# hands the contract the epoch and the classes it read. Where the run
# names no server, or the target has no pg, it runs nothing.

require_relative "../../../conformance"

Contracts::Conformance.run("postgres_timestamps", application: false, database: :postgres, plan: :required) do |check|
  table = check.table(:timestamps) do |t|
    t.datetime :observed_at
    t.datetime :required_at, null: false
  end
  plain = Class.new(ActiveRecord::Base) { self.table_name = table }
  zoned = Class.new(ActiveRecord::Base) { self.table_name = table }
  Object.const_set(:SigfactoryPlainTimestamp, plain)
  Object.const_set(:SigfactoryZonedTimestamp, zoned)
  plain.time_zone_aware_attributes = false
  zoned.time_zone_aware_attributes = true
  zoned.time_zone_aware_types = [:datetime]
  stamp = Time.utc(2022, 7, 8, 9, 10, 11)
  Time.use_zone("Tokyo") do
    saved = plain.create!(observed_at: stamp, required_at: stamp)
    absent = plain.create!(required_at: stamp)
    ActiveRecord::Base.connection.execute("INSERT INTO #{table} (observed_at, required_at) VALUES ('infinity', '-infinity')")
    infinite = plain.order(:id).last.id
    without_zone = check.observing { plain.find(saved.id).observed_at }
    with_zone = check.observing { zoned.find(saved.id).observed_at }
    reads = [plain.find(infinite), zoned.find(infinite)]
    stored_nil = plain.find(absent.id).observed_at.nil? && zoned.find(absent.id).observed_at.nil?
    unset_required = plain.new.required_at.nil? && zoned.new.required_at.nil?
    check.holds("a model reads a Time, and a zone aware one a TimeWithZone") do
      without_zone.instance_of?(Time) && with_zone.instance_of?(ActiveSupport::TimeWithZone)
    end
    check.holds("both read the epoch that was stored") { without_zone.to_i == stamp.to_i && with_zone.to_i == stamp.to_i }
    check.holds("both read nil where nothing is stored, and on a new record") { stored_nil && unset_required }
    shown = ->(values) { values.map { [_1.class.name, _1.to_s] }.uniq.then { _1.one? ? _1.first : _1 } }
    infinity = shown.(reads.map(&:observed_at))
    negative_infinity = shown.(reads.map(&:required_at))
    check.holds("both read infinity and -infinity as a Float") do
      infinity == ["Float", "Infinity"] && negative_infinity == ["Float", "-Infinity"]
    end
    check.saw(stored: stamp.to_i, plain: without_zone.class.name, zoned: with_zone.class.name,
      plain_epoch: without_zone.to_i, zoned_epoch: with_zone.to_i, stored_nil:, unset_required:, infinity:, negative_infinity:)
  end
end

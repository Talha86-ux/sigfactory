# frozen_string_literal: true

# Observes how the target's locked Active Record reads a Postgres timestamp
# column: a Time without time zone awareness, a TimeWithZone with it, nil when
# nothing is stored, and a Float for Postgres' infinity and -infinity, which
# the Postgres type casts before Active Record's own codec sees them. It runs
# in the target's bundle against the database SIGFACTORY_POSTGRES_URL names, in
# a table of its own that it drops, and checks each loaded source against the
# plan's archive digests.

require "digest"
require "json"

plan = JSON.parse(File.read(ARGV.fetch(0)))
if plan["unresolved"]
  puts JSON.pretty_generate(plan)
  exit
end
url = ENV["SIGFACTORY_POSTGRES_URL"]
unless url
  puts JSON.pretty_generate(unresolved: "no Postgres database for the datetime conformance")
  exit
end

require "active_record"
begin
  require "pg"
rescue LoadError
  # A target on another database has no pg in its bundle, and needs no conformance.
  puts JSON.pretty_generate(unresolved: "no pg in the target bundle")
  exit
end
matched = plan.fetch("sources").all? do |path, row|
  gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
  gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
end
unless matched
  puts JSON.pretty_generate(unresolved: "Postgres datetime conformance source mismatch")
  exit
end

ActiveRecord::Base.establish_connection(url)
ActiveRecord::Base.logger = nil
table = "sigfactory_conformance_datetimes"
connection = ActiveRecord::Base.connection
connection.create_table(table, force: true) do |t|
  t.datetime :observed_at
  t.datetime :required_at, null: false
end
begin
  plain = Class.new(ActiveRecord::Base) { self.table_name = table }
  zoned = Class.new(ActiveRecord::Base) { self.table_name = table }
  Object.const_set(:SigfactoryConformancePlainDate, plain)
  Object.const_set(:SigfactoryConformanceZonedDate, zoned)
  plain.time_zone_aware_attributes = false
  zoned.time_zone_aware_attributes = true
  zoned.time_zone_aware_types = [:datetime]
  stamp = Time.utc(2022, 7, 8, 9, 10, 11)
  evidence = Time.use_zone("Tokyo") do
    saved = plain.create!(observed_at: stamp, required_at: stamp)
    absent = plain.create!(required_at: stamp)
    connection.execute("INSERT INTO #{table} (observed_at, required_at) VALUES ('infinity', '-infinity')")
    infinite = plain.order(:id).last.id
    without_zone = plain.find(saved.id).observed_at
    with_zone = zoned.find(saved.id).observed_at
    reads = [plain.find(infinite), zoned.find(infinite)]
    { plain: without_zone.instance_of?(Time), zoned: with_zone.instance_of?(ActiveSupport::TimeWithZone),
      stored_nil: plain.find(absent.id).observed_at.nil? && zoned.find(absent.id).observed_at.nil?,
      unset_required: plain.new.required_at.nil? && zoned.new.required_at.nil?,
      same_epoch: without_zone.to_i == stamp.to_i && with_zone.to_i == stamp.to_i,
      infinity: reads.all? { _1.observed_at.is_a?(Float) && _1.observed_at == Float::INFINITY },
      negative_infinity: reads.all? { _1.required_at.is_a?(Float) && _1.required_at == -Float::INFINITY } }
  end
ensure
  connection.drop_table(table, if_exists: true)
end
raise "Unexpected Postgres datetime values #{evidence}" unless evidence.values.all?
puts JSON.pretty_generate(plan.merge(observation: evidence))

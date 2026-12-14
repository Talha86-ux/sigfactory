# frozen_string_literal: true

# Runs update and update! on the bundle's own Active Record, on a valid and
# an invalid record of a table of its own in memory, and Time.current with
# and without a zone, and hands the contract one fact: whether a datetime
# column takes a DateTime and reads the same instant back. It boots the
# application for Active Record and Active Support.

require_relative "../../../conformance"

Contracts::Conformance.run("updates", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_update_records) do |t|
    t.string :label
    t.datetime :stamped_at
  end
  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_update_records"
    def self.name = "UpdateRecord"
    validates :label, presence: true
  end

  persistence = File.join(Gem.loaded_specs.fetch("activerecord").full_gem_path, "lib/active_record/persistence.rb")
  calculations = File.join(Gem.loaded_specs.fetch("activesupport").full_gem_path, "lib/active_support/core_ext/time/calculations.rb")
  check.holds("update and update! are the ones of the locked file") do
    %i[update update!].all? { record.instance_method(_1).source_location&.first == persistence }
  end
  check.holds("Time.current is the one of the locked file") { Time.method(:current).source_location&.first == calculations }

  check.observing do
    parcel = record.create!(label: "stamp")
    # A valid set saves and gives true; an invalid one gives false, and
    # update! raises where update gives false.
    check.holds("update gives true when the record saves") { parcel.update(label: "seal") == true }
    check.holds("update gives false when the record does not save") { parcel.update(label: nil) == false }
    parcel.reload
    check.holds("update! gives true when the record saves") { parcel.update!(label: "wax") == true }
    raised = begin
      parcel.update!(label: nil)
      false
    rescue ActiveRecord::RecordInvalid
      true
    end
    check.holds("update! raises when the record does not save") { raised }

    # Time.zone falls back to the default zone, so no zone means neither.
    zone = Time.zone
    default = Time.zone_default
    begin
      Time.zone = "UTC"
      check.holds("Time.current with a zone gives a TimeWithZone") { Time.current.is_a?(ActiveSupport::TimeWithZone) }
      Time.zone_default = nil
      Time.zone = nil
      check.holds("Time.current with no zone gives a Time") { Time.current.instance_of?(Time) }
    ensure
      Time.zone_default = default
      Time.zone = zone
    end
  end

  # A datetime column takes a DateTime, which Active Support converts to
  # the same instant (the same expression as the model query conformance).
  check.saw(datetime_write: record.new(stamped_at: DateTime.new(2020, 1, 2, 3, 4, 5)).stamped_at.to_i == Time.utc(2020, 1, 2, 3, 4, 5).to_i)
end

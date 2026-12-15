# frozen_string_literal: true

# Saves and loads a record on the bundle's own Active Record, on a table
# of its own in memory with a NOT NULL column of each kind. It sees that
# a record from `new` gives nil, that the database refuses a row with no
# value, and that a saved record and a loaded record give a value of the
# kind's class, also for the values nearest to nothing: 0, an empty
# string, and false. On a record with a required owner it sees the phases
# of SavedColumnReaders.lean: the id comes with the first save and stays
# after destroy, and a missing owner is a validation that writes no row.
# It hands the contract the kinds whose reader gave a value. It runs in the bundle that the conformances share, whose
# application gives Active Record.

require_relative "../../../conformance"

Contracts::Conformance.run("saved_column_readers", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_saved_records) do |t|
    t.integer :count, null: false
    t.bigint :total, null: false
    t.string :label, null: false
    t.text :body, null: false
    t.boolean :active, null: false
    t.datetime :sent_at, null: false
  end
  check.table(:sigfactory_saved_owners) { |t| t.string :label, null: false }
  check.table(:sigfactory_saved_parts) do |t|
    t.references :owner, null: false
    t.string :label, null: false
  end
  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_saved_records"
    def self.name = "SavedRecord"
  end
  owner = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_saved_owners"
    def self.name = "SavedOwner"
  end
  part = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_saved_parts"
    def self.name = "SavedPart"
    belongs_to :owner, anonymous_class: owner
  end
  kinds = { integer: :count, bigint: :total, string: :label, text: :body, boolean: :active, datetime: :sent_at }
  classes = { count: [Integer], total: [Integer], label: [String], body: [String], active: [TrueClass, FalseClass], sent_at: [Time, ActiveSupport::TimeWithZone] }
  full = { count: 3, total: 2**40, label: "parcel", body: "by hand", active: true, sent_at: Time.utc(2001, 2, 3, 4, 5, 6) }
  least = { count: 0, total: 0, label: "", body: "", active: false, sent_at: Time.utc(1970, 1, 1) }

  check.observing do
    fresh = record.new
    check.holds("a record from new gives nil for each column") { kinds.values.all? { fresh.public_send(_1).nil? } }
    kinds.each_value do |column|
      check.holds("the database refuses a row with no #{column}") do
        record.new(full.except(column)).save(validate: false)
        false
      rescue ActiveRecord::NotNullViolation
        true
      end
    end
    given = [full, least].flat_map do |values|
      saved = record.create!(values)
      [saved, record.find(saved.id), record.where(id: saved.id).first]
    end
    seen = kinds.select do |_, column|
      given.all? { |row| classes.fetch(column).any? { row.public_send(column).is_a?(_1) } }
    end
    check.holds("a saved record and a loaded record give a value for each kind") { seen.keys == kinds.keys }
    built = part.new
    check.holds("a record from new has no id and no owner id") { built.id.nil? && built.owner_id.nil? && !built.persisted? }
    built.label = "loose"
    built.owner = owner.create!(label: "keeper")
    check.holds("an assigned owner gives an owner id before the row exists") { built.id.nil? && !built.owner_id.nil? && !built.persisted? }
    before = part.count
    refused = part.new(label: "orphan")
    check.holds("a save without the required owner is a validation that writes no row") do
      refused.save == false && refused.id.nil? && part.count == before && refused.errors.details[:owner].any? { _1[:error] == :blank }
    end
    check.holds("the database refuses a row with no owner id") do
      part.new(label: "orphan").save(validate: false)
      false
    rescue ActiveRecord::NotNullViolation
      true
    end
    built.save!
    check.holds("the first save gives the id") { built.persisted? && built.id.is_a?(Integer) }
    built.reload
    check.holds("reload keeps the id") { built.persisted? && built.id.is_a?(Integer) }
    built.destroy
    check.holds("destroy keeps the id and the values") { !built.persisted? && built.destroyed? && built.id.is_a?(Integer) && built.label == "loose" }
    check.saw(kinds: seen.keys.map(&:to_s))
  end
end

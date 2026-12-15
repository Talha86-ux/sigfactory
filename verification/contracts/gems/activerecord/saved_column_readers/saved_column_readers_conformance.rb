# frozen_string_literal: true

# Saves and loads a record on the bundle's own Active Record, on a table
# of its own in memory with a NOT NULL column of each kind. It sees that
# a record from `new` gives nil, that the database refuses a row with no
# value, and that a saved record and a loaded record give a value of the
# kind's class, also for the values nearest to nothing: 0, an empty
# string, and false. It hands the contract the kinds whose reader gave a
# value. It runs in the bundle that the conformances share, whose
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
  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_saved_records"
    def self.name = "SavedRecord"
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
    check.saw(kinds: seen.keys.map(&:to_s))
  end
end

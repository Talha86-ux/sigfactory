# frozen_string_literal: true

# Plucks on the bundle's own Active Record, on tables of its own in
# memory with a NOT NULL column of each kind. It sees that pluck through
# the class, a where, and a loaded relation gives a value of the kind's
# class for each row, also for the values nearest to nothing: 0, an
# empty string, and false. It also sees why the contract leaves out a
# collection: one with a record built on it and not saved gives nil. It
# hands the contract the kinds whose elements were values. It runs in
# the bundle that the conformances share, whose application gives
# Active Record.

require_relative "../../../conformance"

Contracts::Conformance.run("plucked_columns", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_plucked_shelves) { |t| t.string :label }
  check.table(:sigfactory_plucked_rows) do |t|
    t.bigint :sigfactory_plucked_shelf_id
    t.integer :count, null: false
    t.bigint :total, null: false
    t.string :label, null: false
    t.text :body, null: false
    t.boolean :active, null: false
    t.datetime :sent_at, null: false
  end
  # The association finds its class by name, so the classes are constants.
  space = Module.new
  Object.const_set(:SigfactoryPluckedColumns, space)
  row = space.const_set(:Row, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_plucked_rows"
    belongs_to :sigfactory_plucked_shelf, class_name: "SigfactoryPluckedColumns::Shelf", optional: true
  end)
  shelf = space.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_plucked_shelves"
    has_many :sigfactory_plucked_rows, class_name: "SigfactoryPluckedColumns::Row", foreign_key: :sigfactory_plucked_shelf_id
  end)
  kinds = { integer: :count, bigint: :total, string: :label, text: :body, boolean: :active, datetime: :sent_at }
  classes = { count: [Integer], total: [Integer], label: [String], body: [String], active: [TrueClass, FalseClass], sent_at: [Time, ActiveSupport::TimeWithZone] }
  full = { count: 3, total: 2**40, label: "parcel", body: "by hand", active: true, sent_at: Time.utc(2001, 2, 3, 4, 5, 6) }
  least = { count: 0, total: 0, label: "", body: "", active: false, sent_at: Time.utc(1970, 1, 1) }

  check.observing do
    holder = shelf.create!(label: "top")
    [full, least].each { row.create!(**_1, sigfactory_plucked_shelf: holder) }
    loaded = row.where(sigfactory_plucked_shelf_id: holder.id).load
    plucks = lambda do |column|
      [row.pluck(column), row.where.not(id: nil).pluck(column), loaded.pluck(column), row.pluck(column, :id).map(&:first)]
    end
    seen = kinds.select do |_, column|
      plucks.(column).all? { |values| values.size == 2 && values.all? { |value| classes.fetch(column).any? { value.is_a?(_1) } } }
    end
    check.holds("pluck through the class, a where, and a loaded relation gives a value for each kind") { seen.keys == kinds.keys }
    holder.sigfactory_plucked_rows.load
    holder.sigfactory_plucked_rows.build
    check.holds("a collection with a record built on it gives nil for that record") do
      kinds.values.all? { holder.sigfactory_plucked_rows.pluck(_1).count(&:nil?) == 1 }
    end
    check.saw(kinds: seen.keys.map(&:to_s))
  end
end

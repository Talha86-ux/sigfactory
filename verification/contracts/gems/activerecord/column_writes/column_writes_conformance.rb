# frozen_string_literal: true

# Writes columns of records on the bundle's own Active Record, on tables
# of its own in memory, and reads the readers before and after each
# write: the column's own, another column's, and a loaded belongs_to's,
# whose key is written or not. It runs in the bundle that the
# conformances share, whose application gives Active Record.

require_relative "../../../conformance"

# The associations find their classes by name.
module SigfactoryColumnWrites; end

Contracts::Conformance.run("column_writes", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_column_writes_keepers) { |t| t.string :name }
  check.table(:sigfactory_column_writes_parcels) do |t|
    t.integer :keeper_id
    t.string :label
    t.string :note
  end
  scope = "SigfactoryColumnWrites"
  keeper = SigfactoryColumnWrites.const_set(:Keeper, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_column_writes_keepers"
  end)
  parcel = SigfactoryColumnWrites.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_column_writes_parcels"
    belongs_to :keeper, class_name: "#{scope}::Keeper", optional: true
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("_write_attribute is the one of the locked file") do
    ActiveRecord::AttributeMethods::Write.instance_method(:_write_attribute).source_location&.first == File.join(root, "lib/active_record/attribute_methods/write.rb")
  end

  # The queries a block sends, so a reader that gives its loaded target
  # again is told apart from one that loads it.
  queries = lambda do |&block|
    sent = 0
    counter = ->(*, payload) { sent += 1 unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    sent
  end

  seen = check.observing do
    first = keeper.create!(name: "first")
    second = keeper.create!(name: "second")
    record = parcel.create!(keeper: first, label: "a", note: "n")
    record = parcel.find(record.id)
    loaded = record.keeper
    record.label = "b"
    kept = nil
    sent = queries.call { kept = record.keeper }
    column = record.label == "b"
    other_column = record.note == "n"
    record.keeper_id = second.id
    moved = record.keeper
    record.keeper_id = nil
    {
      column:,
      other_column:,
      kept_target: kept.equal?(loaded) && sent.zero?,
      new_target: moved == second,
      nil_target: record.keeper.nil?
    }
  end
  check.holds("a column write changes the column and the belongs_to keyed by it alone") { seen.values.all? }
  check.saw(**seen)
end

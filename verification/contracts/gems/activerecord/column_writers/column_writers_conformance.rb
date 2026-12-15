# frozen_string_literal: true

# Runs Active Record's generated column writers on the bundle's own
# Active Record, on a table of its own in memory, through public_send as
# assign_attributes calls them: each writer returns the value it was
# handed, the column holds that value after it (nil clears a filled
# column), and the record has the same attributes as one built through
# Model.new with the key in the hash. ColumnWriters.lean says the same
# for each case.

require_relative "../../../conformance"
require_relative "column_writer_calls"

Contracts::Conformance.run("column_writers", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_column_writer_parcels) do |t|
    t.string :label
    t.integer :count
  end
  parcel = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_column_writer_parcels"
    def self.name = "ColumnWriterParcel"
  end

  assignment = File.join(Gem.loaded_specs.fetch("activemodel").full_gem_path, "lib/active_model/attribute_assignment.rb")
  check.holds("assign_attributes is the one of the locked file") do
    parcel.instance_method(:assign_attributes).source_location&.first == assignment
  end

  # The writers run inside the evidence block, so the run evidence notes
  # each writer method that the cases call.
  check.observing do
    check.cases(ColumnWriterCalls::CASES) do |_name, (start, column, value)|
      ColumnWriterCalls.answer(parcel, start, column, value)
    end
  end

  # Every case above stopped the run if it differed.
  check.saw(writer: true)
end

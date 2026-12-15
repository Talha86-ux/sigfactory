# frozen_string_literal: true

# Runs Active Record's generated column writers on the bundle's own
# Active Record, on a table of its own in memory: each writer returns
# the value it was handed and leaves the record with the same attributes
# as assigning the same key through Model.new. It also compares its
# observations against ColumnWriters.lean.

require_relative "../../../conformance"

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

  writer_ok = false
  check.observing do
    written = parcel.new
    returned = (written.label = "built")
    matches_hash = written.attributes == parcel.new(label: "built").attributes
    count_written = parcel.new
    count_returned = (count_written.count = 3)
    count_matches = count_written.attributes == parcel.new(count: 3).attributes
    nil_written = parcel.new(label: "built")
    nil_returned = (nil_written.label = nil)
    writer_ok = returned == "built" && matches_hash &&
      count_returned == 3 && count_matches &&
      nil_returned.nil? && nil_written.label.nil?
    check.holds("column writer returns the assigned value and matches hash assignment") { writer_ok }
  end

  check.cases("label_built" => [:label, "built"], "label_empty" => [:label, ""], "count_3" => [:count, 3]) do |_name, (column, val)|
    record = parcel.new
    returned = record.public_send(:"#{column}=", val)
    matches_hash = record.attributes == parcel.new(column => val).attributes
    "#{returned}:#{matches_hash}"
  end

  check.saw(writer: writer_ok)
end

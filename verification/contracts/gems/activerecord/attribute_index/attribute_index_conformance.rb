# frozen_string_literal: true

# Runs a record's `[]` on the bundle's own Active Record, on tables of
# its own in memory: reading a column, an alias, an enum, a stored
# column whose reader the model replaces, and an unknown key. It runs in
# the bundle that the conformances share, whose application gives Active
# Record.

require_relative "../../../conformance"

Contracts::Conformance.run("attribute_index", database: :memory) do |check|
  check.table(:sigfactory_index_parcels) do |t|
    t.string :label, null: false
    t.text :description
    t.string :phase, null: false, default: "r"
  end
  check.table(:sigfactory_index_boards) do |t|
    t.integer :marks_count
  end

  parcel_class = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_index_parcels"
    def self.name = "IndexParcel"
    enum :phase, { ready: "r", packed: "p" }
    alias_attribute :remarks, :description
  end
  board_class = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_index_boards"
    def self.name = "IndexBoard"
    def marks_count = -1
  end

  parcel = parcel_class.create!(label: "nested", description: "note", phase: :ready)
  board = board_class.new.tap { _1.marks_count = 3 }

  inputs = {
    "column" => -> {
      check.holds("[] reads a column as its reader does") { parcel[:label] == parcel.label && parcel[:label].is_a?(String) }
      "column"
    },
    "alias" => -> {
      check.holds("[] reads an alias as its column does") { parcel[:remarks] == parcel.description }
      "alias"
    },
    "enum" => -> {
      check.holds("[] reads an enum as its decoded label") { parcel[:phase] == parcel.phase && parcel[:phase] == "ready" }
      "enum"
    },
    "stored" => -> {
      check.holds("[] reads the stored value even when the reader is overridden") { board[:marks_count] == 3 && board.marks_count == -1 }
      "stored"
    },
    "other" => -> {
      check.holds("[] returns nil for an unknown key") { parcel[:missing_sigfactory_key].nil? }
      "unknown"
    }
  }

  check.cases(inputs) do |_key, run|
    check.observing { run.call }
  end
end

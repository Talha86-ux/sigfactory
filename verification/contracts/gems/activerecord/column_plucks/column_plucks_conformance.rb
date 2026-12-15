# frozen_string_literal: true

# Plucks on the bundle's own Active Record, on a table of its own in
# memory: two columns in each order, the same column twice, and a pair
# with a column that holds no value. It runs in the bundle that the
# conformances share, whose application gives Active Record.

require_relative "../../../conformance"

Contracts::Conformance.run("column_plucks", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_pluck_parcels) do |t|
    t.string :label
    t.string :description
    t.datetime :seen_at
  end
  parcel = Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_pluck_parcels" }

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("pluck is the one of the locked file") do
    parcel.all.method(:pluck).source_location&.first == File.join(root, "lib/active_record/relation/calculations.rb")
  end

  nested = parcel.create!(label: "nested")
  blank = parcel.create!(label: "blank")
  seen = check.observing do
    {
      # Two columns come back in the order asked for. A repeated column is
      # present twice. A column with no value is nil inside the pair.
      ordered: parcel.where(id: nested.id).pluck(:label, :description) == [["nested", nil]],
      flipped: parcel.where(id: nested.id).pluck(:description, :label) == [[nil, "nested"]],
      duplicate: parcel.where(id: nested.id).pluck(:label, :label) == [%w[nested nested]],
      nil_kept: parcel.where(id: blank.id).pluck(:seen_at, :label) == [[nil, "blank"]]
    }
  end
  check.holds("pluck gives the rows the members say") { seen.values.all? }
  check.saw(**seen)

  check.holds("one column gives its values, and three columns a row each") do
    parcel.where(id: nested.id).pluck(:label) == ["nested"] &&
      parcel.where(id: nested.id).pluck(:label, :description, :label) == [["nested", nil, "nested"]]
  end
end

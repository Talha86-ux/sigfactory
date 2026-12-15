# frozen_string_literal: true

# Count distinct stamps on two tables made here. No application model,
# row or connection is used for these counts.

require_relative "../../../conformance"

module SigfactoryCollectionCounts; end

Contracts::Conformance.run("collection_counts", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_count_shelves) { |t| t.string :label }
  check.table(:sigfactory_count_parcels) { |t| t.integer :shelf_id; t.integer :stamp }
  parcel = SigfactoryCollectionCounts.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_count_parcels"
  end)
  shelf = SigfactoryCollectionCounts.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_count_shelves"
    has_many :parcels, class_name: "SigfactoryCollectionCounts::Parcel", foreign_key: :shelf_id
    has_many :batches, -> { group(:stamp) }, class_name: "SigfactoryCollectionCounts::Parcel", foreign_key: :shelf_id
  end)
  row = shelf.create!
  [1, 1, 2, nil].each { |stamp| parcel.create!(shelf_id: row.id, stamp:) }
  check.observing do
    refused = begin
      row.parcels.count("distinct stamp") { true }
      false
    rescue ArgumentError
      true
    end
    check.saw(plain: row.parcels.count("distinct stamp"), empty: shelf.create!.parcels.count("distinct stamp"),
      grouped: row.batches.count("distinct stamp").is_a?(Hash), block_refused: refused)
  end
end

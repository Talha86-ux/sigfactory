# frozen_string_literal: true

# Runs a sample zero-argument model factory on the bundle's own Active
# Record, on tables of its own in memory: a factory that creates a record
# and a child association returns the created record with the child
# persisted, and a failing child association write raises instead of
# returning. It runs in the bundle that the conformances share, whose
# application gives Active Record.

require_relative "../../conformance"

Contracts::Conformance.run("record_factories", database: :memory) do |check|
  check.table(:sigfactory_factory_shelves) {}
  check.table(:sigfactory_factory_parcels) do |t|
    t.integer :shelf_id, null: false
    t.string :label, null: false
  end

  module SigfactoryRecordFactoryConformance
    class Shelf < ActiveRecord::Base
      self.table_name = "sigfactory_factory_shelves"
      has_many :parcels, class_name: "SigfactoryRecordFactoryConformance::Parcel", foreign_key: :shelf_id

      def self.create_factory_sample
        shelf = Shelf.create!
        shelf.parcels.create!(label: "factory")
        shelf
      end

      def self.create_invalid_factory_sample
        shelf = Shelf.create!
        shelf.parcels.create!(label: nil)
        shelf
      end
    end

    class Parcel < ActiveRecord::Base
      self.table_name = "sigfactory_factory_parcels"
      belongs_to :shelf, class_name: "SigfactoryRecordFactoryConformance::Shelf"
    end
  end

  check.cases("completed" => true, "failed" => false) do |_key, completed|
    check.observing do
      if completed
        record = SigfactoryRecordFactoryConformance::Shelf.create_factory_sample
        child = record.parcels.first!
        check.holds("the factory returns the created record") { record.instance_of?(SigfactoryRecordFactoryConformance::Shelf) }
        check.holds("the child association write creates a child for the record") { child.instance_of?(SigfactoryRecordFactoryConformance::Parcel) && child.shelf_id == record.id }
        "record"
      else
        rejected = begin
          SigfactoryRecordFactoryConformance::Shelf.create_invalid_factory_sample
          false
        rescue ActiveRecord::NotNullViolation
          true
        end
        check.holds("a failing child write raises instead of returning") { rejected }
        "none"
      end
    end
  end
end

# frozen_string_literal: true

# Exercise assignment and subclass selection on tables made for this run.
require_relative "../../../conformance"

Contracts::Conformance.run("construction", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_construction_shelves) { |t| t.string :type }
  check.table(:sigfactory_construction_keepers) { |t| t.string :name }
  check.table(:sigfactory_construction_parcels) do |t|
    t.string :label
    t.integer :shelf_id
    t.integer :keeper_id
  end

  module ConstructionShop
    class Shelf < ActiveRecord::Base
      self.table_name = "sigfactory_construction_shelves"
    end

    class SpecialShelf < Shelf
    end

    class Keeper < ActiveRecord::Base
      self.table_name = "sigfactory_construction_keepers"
    end

    class Parcel < ActiveRecord::Base
      self.table_name = "sigfactory_construction_parcels"
      belongs_to :shelf
      belongs_to :keeper
    end
  end

  check.observing do
    shelf = ConstructionShop::Shelf.new
    keeper = ConstructionShop::Keeper.new
    yielded = nil
    record = ConstructionShop::Parcel.new(shelf:, keeper:, label: "built") { yielded = _1 }
    special = ConstructionShop::Shelf.new(type: ConstructionShop::SpecialShelf.sti_name)
    unknown = begin
      ConstructionShop::Parcel.new(missing: 1)
      false
    rescue ActiveModel::UnknownAttributeError
      true
    end
    raw = ActionController::Parameters.new(label: "raw")
    unpermitted = begin
      ConstructionShop::Parcel.new(raw)
      false
    rescue ActiveModel::ForbiddenAttributesError
      true
    end
    permitted = ConstructionShop::Parcel.new(raw.permit(:label))
    # Each key of the hash goes through its writer, and the writer gives
    # back what it was handed. It is called as assign_attributes calls it:
    # an assignment expression gives the value whatever the writer returns.
    written = ConstructionShop::Parcel.new
    returned = written.public_send(:label=, "built")
    evidence = { record: record.instance_of?(ConstructionShop::Parcel) && record.new_record? && record.label == "built",
      block: yielded.equal?(record), subclass: special.instance_of?(ConstructionShop::SpecialShelf) && special.is_a?(ConstructionShop::Shelf),
      unknown_rejected: unknown, unpermitted_rejected: unpermitted,
      permitted: permitted.instance_of?(ConstructionShop::Parcel) && permitted.label == "raw",
      writer: returned == "built" && written.attributes == ConstructionShop::Parcel.new(label: "built").attributes }
    check.holds("a single hash builds the record through its writers") { evidence.values.all? }
    check.saw(**evidence)
  end
end

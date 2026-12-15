# frozen_string_literal: true

# Runs the association macros on the bundle's own Active Record, on tables
# of its own in memory: a scope lambda runs on the target's relation, so
# its self is the target's query, the options the association contract
# recognizes are taken, an option it does not know raises, and a block
# extends the association. It runs in the bundle that the conformances
# share, whose application gives Active Record.

require_relative "../../../conformance"

# The associations find their classes by name.
module SigfactoryAssociationMacros; end

Contracts::Conformance.run("association_macros", database: :memory) do |check|
  check.table(:sigfactory_macro_shelves) { |t| t.string :name }
  check.table(:sigfactory_macro_parcels) do |t|
    t.integer :shelf_id
    t.string :label
  end
  check.table(:sigfactory_macro_stamps) do |t|
    t.integer :parcel_id
    t.string :code
  end
  scopes = []
  stamp = SigfactoryAssociationMacros.const_set(:Stamp, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_macro_stamps"
    belongs_to :parcel, class_name: "SigfactoryAssociationMacros::Parcel", optional: true
  end)
  parcel = SigfactoryAssociationMacros.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_macro_parcels"
    belongs_to :shelf, class_name: "SigfactoryAssociationMacros::Shelf"
    has_one :stamp, -> { scopes << self; order(:code) }, class_name: "SigfactoryAssociationMacros::Stamp", dependent: :destroy
  end)
  shelf = SigfactoryAssociationMacros.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_macro_shelves"
    has_many :parcels, -> { scopes << self; order(:label) }, class_name: "SigfactoryAssociationMacros::Parcel", dependent: :destroy do
      def heading = "Shelf parcels"
    end
    has_many :stamps, through: :parcels, class_name: "SigfactoryAssociationMacros::Stamp"
  end)

  holder = shelf.create!(name: "front")
  holder.parcels.create!(label: "b").create_stamp!(code: "x")
  holder.parcels.create!(label: "a")

  check.observing do
    check.holds("a has_many scope lambda runs on the target's relation") do
      holder.parcels.map(&:label) == %w[a b] && scopes.any? { _1.is_a?(ActiveRecord::Relation) && _1.model == parcel }
    end
    check.holds("a has_one scope lambda runs on the target's relation") do
      scopes.clear
      holder.parcels.find_by(label: "b").stamp.code == "x" && scopes.any? { _1.is_a?(ActiveRecord::Relation) && _1.model == stamp }
    end
    check.holds("a block extends the association") { holder.parcels.heading == "Shelf parcels" }
    check.holds("a through declaration reads through its source") { holder.stamps.map(&:code) == ["x"] }
    check.holds("an option the builder does not know raises") do
      Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_macro_shelves" }.has_many(:parcels, sigfactory_unknown: true)
      false
    rescue ArgumentError
      true
    end
  end
end

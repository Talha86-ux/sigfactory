# frozen_string_literal: true

# Extends has_many collections on the bundle's own Active Record, on
# tables of its own in memory: one with a named module (`extend:`), and
# one with a block whose method sums a column of a type of its own over
# one value of an enum. It sees the module answer on the collection and
# on the relations that follow it, and not on an unrelated query or on
# the loaded Array, and it sees the block's sum decoded by the column's
# type. It hands the contract the names that ActiveRecord::Relation and
# CollectionProxy already answer, which a module's method must not take.
# It runs in the bundle that the conformances share, whose application
# gives Active Record.

require_relative "../../../conformance"

# The associations find their classes by name, and a block's module is a
# constant of the owner.
module SigfactoryAssociationExtensions
  # A value type of its own, as an application's money type is: it sums
  # to itself, and the column's type decodes the SQL sum to it.
  Cents = Struct.new(:cents) do
    def +(other) = Cents.new(cents + other.cents)
  end

  module ShelfListing
    def heading = "Shelf parcels"
  end
end

Contracts::Conformance.run("association_extensions", database: :memory, plan: :required) do |check|
  # Active Model is loaded with the application, inside the run.
  SigfactoryAssociationExtensions.const_set(:CentsType, Class.new(ActiveModel::Type::Value) do
    cents = SigfactoryAssociationExtensions::Cents
    define_method(:cast) { |value| value.nil? || value.is_a?(cents) ? value : cents.new(Integer(value)) }
    define_method(:serialize) { |value| value&.cents }
    define_method(:deserialize) { |value| value.nil? ? nil : cents.new(Integer(value)) }
  end)
  check.table(:sigfactory_extension_shelves) { |t| t.string :label }
  check.table(:sigfactory_extension_parcels) do |t|
    t.integer :shelf_id, null: false
    t.string :label, null: false
    t.string :phase, null: false, default: "r"
    t.integer :amount
  end
  space = SigfactoryAssociationExtensions
  parcel = space.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_extension_parcels"
    enum :phase, { ready: "r", packed: "p" }, default: "ready"
    attribute :amount, SigfactoryAssociationExtensions::CentsType.new
    belongs_to :shelf, class_name: "SigfactoryAssociationExtensions::Shelf"
  end)
  shelf = space.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_extension_shelves"
    has_many :parcels, -> { order(:label, :id) }, class_name: "SigfactoryAssociationExtensions::Parcel",
      extend: SigfactoryAssociationExtensions::ShelfListing
    has_many :priced_parcels, class_name: "SigfactoryAssociationExtensions::Parcel", foreign_key: :shelf_id do
      def packed_total = where(phase: "packed").sum(:amount)
    end
  end)

  extension = nil
  block_extension = nil
  check.observing do
    owner = shelf.create!
    nested = owner.parcels.create!(label: "nested")
    owner.parcels.create!(label: "other")
    negated = owner.parcels.where.not(label: "missing")
    extension = {
      proxy: owner.parcels.heading, filtered: owner.parcels.where(label: "nested").heading, negated: negated.heading,
      chained: negated.order(label: :desc).limit(1).includes(:shelf).heading,
      independent: parcel.where(label: "nested").respond_to?(:heading), array: owner.parcels.to_a.respond_to?(:heading)
    }
    check.holds("a module that extends a collection answers on the collection and the relations that follow it, and not elsewhere") do
      extension == { proxy: "Shelf parcels", filtered: "Shelf parcels", negated: "Shelf parcels", chained: "Shelf parcels",
        independent: false, array: false }
    end

    nested.update!(amount: space::Cents.new(19), phase: "packed")
    proxy = owner.priced_parcels
    evidence = {
      owner: proxy.method(:packed_total).owner == shelf.const_get(:PricedParcelsAssociationExtension, false),
      proxy: proxy.packed_total,
      filtered: proxy.where(id: nested.id).packed_total,
      empty: shelf.create!.priced_parcels.packed_total,
      none: proxy.none.packed_total,
      independent: parcel.where(id: nested.id).respond_to?(:packed_total)
    }
    block_extension = evidence.transform_values { _1.is_a?(space::Cents) ? ["Cents", _1.cents] : _1 }
    check.holds("a block's module is the owner's constant, and its sum is the column's type on rows and 0 on none") do
      block_extension == { owner: true, proxy: ["Cents", 19], filtered: ["Cents", 19], empty: ["Cents", 0], none: 0, independent: false }
    end
  end

  reserved = [ActiveRecord::Relation, ActiveRecord::Associations::CollectionProxy].flat_map do |klass|
    klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
  end.map(&:to_s).uniq.sort
  check.saw(extension:, block_extension:, reserved_relation_methods: reserved)
end

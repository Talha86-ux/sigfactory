# frozen_string_literal: true

# Tests the generated readers on records made in the shop alone.
# The examples include a subclass, a class outside the list and no delegate.

require_relative "../../../conformance"

Contracts::Conformance.run("delegated_types", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_parcels) { |t| t.string :contents_type; t.integer :contents_id }
  check.table(:sigfactory_cartons) { |t| t.string :type }
  check.table(:sigfactory_pouches)
  check.table(:sigfactory_sacks)
  Object.const_set(:SigfactoryCarton, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_cartons" })
  Object.const_set(:SigfactoryCrate, Class.new(SigfactoryCarton))
  Object.const_set(:SigfactoryParcels, Module.new)
  SigfactoryParcels.const_set(:Pouch, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_pouches" })
  Object.const_set(:SigfactorySack, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_sacks" })
  parcel = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_parcels"
    def self.name = "SigfactoryParcel"
    delegated_type :contents, types: %w[SigfactoryCarton SigfactoryParcels::Pouch], optional: true
  end

  singulars = parcel.contents_types.to_h { [_1, _1.tableize.tr("/", "_").singularize] }
  check.holds("the readers are named by the singular of each listed class") do
    singulars.values.all? { parcel.method_defined?(:"#{_1}?") && parcel.method_defined?(_1.to_sym) }
  end

  answers = check.observing do
    stored = {
      "carton" => SigfactoryCarton.create!, "crate" => SigfactoryCrate.create!, "pouch" => SigfactoryParcels::Pouch.create!,
      "sack" => SigfactorySack.create!, "none" => nil
    }
    stored.to_h do |key, contents|
      record = parcel.create!(contents:).reload
      [key, [record.sigfactory_carton?, record.sigfactory_carton.class.name, record.sigfactory_parcels_pouch?,
             record.sigfactory_parcels_pouch.class.name, record.contents.class.name]]
    end
  end
  check.holds("a subclass stores its base class's name") { parcel.where(contents_type: "SigfactoryCarton").count == 2 }

  check.saw(singulars:, answers:)
end

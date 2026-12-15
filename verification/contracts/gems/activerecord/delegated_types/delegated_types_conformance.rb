# frozen_string_literal: true

# Reads the lists of delegated_type in the booted application: each model
# that defines <role>_types itself, with each listed class and the
# singular its readers are named by. Then it makes tables and models of
# its own in memory, with a delegated_type over two classes, one in a
# module, and stores a delegate of each listed class, of a subclass of
# one, of a class outside the list, and none. It hands the contract the
# lists, the singulars Active Record made, and what the readers gave.

require_relative "../../../conformance"

Contracts::Conformance.run("delegated_types", database: :memory, plan: :required) do |check|
  # The application's own lists, read before the made-up models exist.
  Rails.application.eager_load!
  lists = {}
  ActiveRecord::Base.descendants.select(&:name).sort_by(&:name).each do |model|
    model.reflect_on_all_associations(:belongs_to).select(&:polymorphic?).each do |reflection|
      reader = :"#{reflection.name}_types"
      next unless model.singleton_methods(false).include?(reader)

      rows = model.public_send(reader).map { |listed| { "listed" => listed, "singular" => listed.tableize.tr("/", "_").singularize } }
      (lists[model.name] ||= []).concat(rows)
    end
  end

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

  check.saw(singulars:, answers:, lists: lists.transform_values { |rows| rows.uniq.sort_by { _1.fetch("listed") } })
end

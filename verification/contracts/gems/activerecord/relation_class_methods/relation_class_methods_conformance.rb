# frozen_string_literal: true

# Runs a model's public class method on a relation on the bundle's own
# Active Record, on a table of its own in memory: calling the class
# method on a filtered relation runs it scoped to that relation. It
# hands the contract the names that ActiveRecord::Relation and
# CollectionProxy already answer, which are not delegated. It runs in
# the bundle that the conformances share, whose application gives Active
# Record.

require_relative "../../../conformance"

Contracts::Conformance.run("relation_class_methods", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_class_method_parcels) do |t|
    t.string :label, null: false
  end
  parcel = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_class_method_parcels"
    def self.name = "ClassMethodParcel"
    def self.labelled = where.not(label: "")
  end

  class_method = nil
  check.observing do
    parcel.create!(label: "tagged")
    class_method = parcel.where(label: "missing").labelled.count.zero? &&
      parcel.where(label: "tagged").labelled.model == parcel &&
      parcel.where(label: "tagged").labelled.count == 1
    check.holds("a public class method runs scoped on a relation") { class_method }
  end

  reserved = [ActiveRecord::Relation, ActiveRecord::Associations::CollectionProxy].flat_map do |klass|
    klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
  end.map(&:to_s).uniq.sort
  check.saw(class_method:, reserved_relation_methods: reserved)
end

# frozen_string_literal: true

# Runs a model's public class method on a relation on the bundle's own
# Active Record, on tables of its own in memory: calling the class
# method on a filtered relation runs it scoped to that relation, and a
# relation and an association proxy give what the model's method gives,
# with the model as self, on the first call and on the one after it. It
# hands the contract the names that ActiveRecord::Relation and
# CollectionProxy already answer, which are not delegated. It runs in
# the bundle that the conformances share, whose application gives Active
# Record.

require_relative "../../../conformance"

Contracts::Conformance.run("relation_class_methods", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_class_method_shelves) { |t| t.string :name }
  check.table(:sigfactory_class_method_parcels) do |t|
    t.string :label, null: false
    t.integer :shelf_id
  end
  parcel = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_class_method_parcels"
    def self.name = "ClassMethodParcel"
    def self.labelled = where.not(label: "")
    def self.holder = self
    def self.word = "word"
  end
  shelf = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_class_method_shelves"
    def self.name = "ClassMethodShelf"
    has_many :parcels, anonymous_class: parcel, foreign_key: :shelf_id
  end

  class_method = nil
  check.observing do
    parcel.create!(label: "tagged")
    class_method = parcel.where(label: "missing").labelled.count.zero? &&
      parcel.where(label: "tagged").labelled.model == parcel &&
      parcel.where(label: "tagged").labelled.count == 1
    check.holds("a public class method runs scoped on a relation") { class_method }
    # The first call goes through method_missing, which defines the
    # method on the model's relation class; the second calls that method.
    check.holds("a relation and a proxy give what the model's class method gives, with the model as self") do
      proxy = shelf.create!(name: "top").parcels
      [parcel.where(label: "tagged"), proxy].all? do |relation|
        2.times.all? { relation.holder.equal?(parcel) && relation.word == "word" }
      end
    end
  end

  reserved = [ActiveRecord::Relation, ActiveRecord::Associations::CollectionProxy].flat_map do |klass|
    klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
  end.map(&:to_s).uniq.sort
  check.saw(class_method:, reserved_relation_methods: reserved)
end

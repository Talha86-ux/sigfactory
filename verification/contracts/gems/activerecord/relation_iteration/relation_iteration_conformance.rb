# frozen_string_literal: true

# Runs each on the bundle's own Active Record, on tables of its own in
# memory: a relation, an empty relation, a has_many collection, and a
# query through it (an association relation) each
# yield their records to a block and return the same records, give an
# enumerator of them without a block, and refuse an argument. It runs in
# the bundle that the conformances share, whose application gives Active
# Record.

require_relative "../../../conformance"

# The collection finds its class by name.
module SigfactoryRelationIteration; end

Contracts::Conformance.run("relation_iteration", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_iteration_shelves) { |t| t.string :label }
  check.table(:sigfactory_iterated_records) do |t|
    t.integer :shelf_id
    t.string :label
  end
  record = SigfactoryRelationIteration.const_set(:Record, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_iterated_records" })
  shelf = SigfactoryRelationIteration.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_iteration_shelves"
    has_many :records, class_name: "SigfactoryRelationIteration::Record", foreign_key: :shelf_id
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("each is the delegation of the locked file") do
    ActiveRecord::Relation.instance_method(:each).source_location&.first == File.join(root, "lib/active_record/relation/delegation.rb")
  end
  check.holds("a collection's records are the ones of the locked file") do
    ActiveRecord::Associations::CollectionProxy.instance_method(:records).source_location&.first ==
      File.join(root, "lib/active_record/associations/collection_proxy.rb")
  end

  # Each yields the records it holds and returns the same array, and the
  # enumerator gives those records and returns the same array too.
  iterates = lambda do |relation|
    records = relation.records
    yielded = []
    result = relation.each { |row| yielded << row; :ignored }
    enumerator = relation.each
    result.equal?(records) && yielded == records && yielded.all? { _1.is_a?(relation.model) } &&
      enumerator.is_a?(Enumerator) && enumerator.to_a == records && enumerator.each { :ignored }.equal?(records)
  end

  check.observing do
    stocked = shelf.create!(label: "stocked")
    2.times { |index| record.create!(shelf_id: stocked.id, label: "row #{index}") }
    relation = record.where(shelf_id: stocked.id)
    check.holds("a relation yields its records and returns them") { relation.records.any? && iterates.(relation) }
    check.holds("a collection yields its records and returns them") { stocked.records.records.any? && iterates.(stocked.records) }
    associated = stocked.records.where.not(label: nil)
    check.holds("an association relation yields its records and returns them") do
      associated.is_a?(ActiveRecord::AssociationRelation) && associated.records.any? && iterates.(associated)
    end
    empty = relation.where(label: "missing")
    check.holds("an empty relation yields nothing and returns its empty records") { empty.records.empty? && iterates.(empty) }
    check.holds("each refuses an argument") do
      relation.each(:extra)
      false
    rescue ArgumentError
      true
    end
  end
end

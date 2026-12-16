# frozen_string_literal: true

# Runs find_each and find_in_batches on the bundle's own Active Record,
# on tables of its own in memory: on a relation, on a loaded relation, on
# a has_many collection, and on the model's class, each yields its
# records one by one or as arrays of them and returns nil, and without a
# block gives an enumerator of what the block would take. It also checks
# that each of these answers with the def of the locked files: the
# relation and the collection with Batches, the class with the delegate
# line of Querying. It runs in the bundle that the conformances share,
# whose application gives Active Record.

require_relative "../../../conformance"

# The collection finds its class by name.
module SigfactoryRelationBatches; end

Contracts::Conformance.run("relation_batches", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_batch_shelves) { |t| t.string :label }
  check.table(:sigfactory_batched_records) do |t|
    t.integer :shelf_id
    t.string :label
  end
  record = SigfactoryRelationBatches.const_set(:Record, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_batched_records" })
  shelf = SigfactoryRelationBatches.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_batch_shelves"
    has_many :records, class_name: "SigfactoryRelationBatches::Record", foreign_key: :shelf_id
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  batches = File.join(root, "lib/active_record/relation/batches.rb")
  %i[find_each find_in_batches].each do |name|
    check.holds("a relation and a collection answer #{name} with Batches of the locked file") do
      [record.all.class, shelf.new.records.class].all? do |made|
        method = made.instance_method(name)
        method.owner == ActiveRecord::Batches && method.source_location&.first == batches
      end
    end
    check.holds("a model's class answers #{name} with the delegate line of Querying") do
      method = record.singleton_class.instance_method(name)
      method.owner == ActiveRecord::Querying && method.source_location&.first == File.join(root, "lib/active_record/querying.rb")
    end
  end

  # find_each yields each record and returns nil, and its enumerator
  # gives the same records and returns nil too; find_in_batches yields
  # arrays of them, in batches of the size asked.
  batched = lambda do |rows, model, expected|
    each = []
    in_batches = []
    returned = [rows.find_each(batch_size: 2) { |row| each << row }, rows.find_in_batches(batch_size: 2) { |batch| in_batches << batch }]
    enumerators = [rows.find_each(batch_size: 2), rows.find_in_batches(batch_size: 2)]
    returned == [nil, nil] && each.map(&:id) == expected && each.all? { _1.instance_of?(model) } &&
      in_batches.all? { _1.instance_of?(Array) && _1.size <= 2 && _1.all? { |row| row.instance_of?(model) } } && in_batches.flatten.map(&:id) == expected &&
      enumerators.all?(Enumerator) && enumerators.first.map(&:id) == expected && enumerators.last.to_a.flatten.map(&:id) == expected &&
      enumerators.map { |enumerator| enumerator.each { :ignored } } == [nil, nil]
  end

  check.observing do
    stocked = shelf.create!(label: "stocked")
    ids = Array.new(5) { |index| record.create!(shelf_id: stocked.id, label: "row #{index}").id }
    relation = record.where(shelf_id: stocked.id)
    check.holds("a relation yields its records and returns nil") { batched.(relation, record, ids) }
    check.holds("a loaded relation yields its records and returns nil") { batched.(relation.load, record, ids) }
    check.holds("a collection yields its records and returns nil") { batched.(stocked.records, record, ids) }
    check.holds("a model's class yields its records and returns nil") { batched.(record, record, ids) }
    check.holds("an empty relation yields nothing and returns nil") { batched.(relation.where(label: "missing"), record, []) }
  end
end

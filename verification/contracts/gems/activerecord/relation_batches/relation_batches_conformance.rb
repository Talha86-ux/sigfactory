# frozen_string_literal: true

# Runs find_each, find_in_batches, and in_batches on the bundle's own
# Active Record, on tables of its own in memory: on a relation, on a
# loaded relation, on a has_many collection, and on the model's class,
# each yields its records one by one, as arrays of them, or as relations
# of the model (association relations on a collection), and returns nil, and without a block gives an enumerator
# of what the block would take, a BatchEnumerator for in_batches. It also
# checks that each of these answers with the def of the locked files: the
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
  %i[find_each find_in_batches in_batches].each do |name|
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

  # in_batches yields each batch as a relation of the class Active Record
  # makes for the model and returns nil; without a block it returns a
  # BatchEnumerator over the same batches. A collection's batches are of
  # the model's association relation class, so the contract's block there
  # takes untyped.
  sliced = lambda do |rows, model, expected, made = :ActiveRecord_Relation|
    yielded = []
    returned = rows.in_batches(of: 2) { |batch| yielded << batch }
    batches = rows.in_batches(of: 2)
    made = model.const_get(made)
    returned.nil? && yielded.all? { _1.instance_of?(made) } && yielded.flat_map { _1.map(&:id) } == expected &&
      batches.instance_of?(ActiveRecord::Batches::BatchEnumerator) && batches.flat_map { _1.map(&:id) } == expected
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
    check.holds("in_batches on a relation yields relations of the model and returns nil") { sliced.(relation, record, ids) }
    check.holds("in_batches on a loaded relation yields relations of the model and returns nil") { sliced.(relation.load, record, ids) }
    check.holds("in_batches on a collection yields association relations of the model and returns nil") do
      sliced.(stocked.records, record, ids, :ActiveRecord_AssociationRelation)
    end
    check.holds("in_batches on a model's class yields relations of the model and returns nil") { sliced.(record, record, ids) }
  end
end

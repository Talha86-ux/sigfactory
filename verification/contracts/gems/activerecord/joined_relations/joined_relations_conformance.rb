# frozen_string_literal: true

# Joins on the bundle's own Active Record, on tables of its own in memory:
# an inner join drops a row whose parent is gone, a left join keeps it
# with the parent's id NULL, left_joins is left_outer_joins, distinct and
# a join by SQL keep the model, and each query method on a has_many and a
# through collection gives a relation of the collection's model. It runs
# in the bundle that the conformances share, whose application gives
# Active Record.

require_relative "../../../conformance"

# The associations find their classes by name.
module SigfactoryJoinedRelations; end

Contracts::Conformance.run("joined_relations", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_join_shelves) { |t| t.string :label }
  check.table(:sigfactory_join_keepers) { |t| t.string :label }
  check.table(:sigfactory_join_parcels) do |t|
    t.integer :shelf_id
    t.integer :keeper_id
    t.string :label
  end
  check.table(:sigfactory_join_tags) do |t|
    t.integer :parcel_id
    t.string :description
  end
  scope = "SigfactoryJoinedRelations"
  keeper = SigfactoryJoinedRelations.const_set(:Keeper, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_join_keepers" })
  parcel = SigfactoryJoinedRelations.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_join_parcels"
    belongs_to :shelf, class_name: "#{scope}::Shelf", optional: true
    belongs_to :keeper, class_name: "#{scope}::Keeper", optional: true
    has_many :tags, class_name: "#{scope}::Tag"
  end)
  tag = SigfactoryJoinedRelations.const_set(:Tag, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_join_tags"
    belongs_to :parcel, class_name: "#{scope}::Parcel", optional: true
  end)
  shelf = SigfactoryJoinedRelations.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_join_shelves"
    has_many :parcels, class_name: "#{scope}::Parcel"
    has_many :tags, through: :parcels, class_name: "#{scope}::Tag"
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("joins and left_outer_joins are the ones of the locked file") do
    %i[joins left_outer_joins includes distinct].all? do
      ActiveRecord::Relation.instance_method(_1).source_location&.first == File.join(root, "lib/active_record/relation/query_methods.rb")
    end
  end

  # Each query method on the collection gives a relation of the
  # collection's model, which still answers where, the next query method,
  # and pluck, and reads rows of that model. A method the collection does
  # not answer is false.
  queries = { includes: :association, eager_load: :association, preload: :association,
    joins: :association, left_joins: :association, left_outer_joins: :association,
    group: :id, regroup: :id, reorder: :id, reselect: :column }
  tried = lambda do |collection, model, association:, column:|
    queries.to_h do |name, argument|
      next [name.to_s, false] unless collection.respond_to?(name)
      relation = collection.public_send(name, { association:, id: :id, column: }.fetch(argument))
      follow = relation.where(column => "nested").order(:id)
      [name.to_s, relation.is_a?(ActiveRecord::Relation) && relation.model == model && follow.model == model &&
        follow.pluck(:id).is_a?(Array) && relation.to_a.all?(model)]
    end
  end

  stocked = shelf.create!(label: "stocked")
  held = keeper.create!(label: "held")
  nested = parcel.create!(shelf: stocked, keeper: held, label: "nested")
  tag.create!(parcel: nested, description: "nested")
  # An inner join drops a row whose parent is gone. A left join keeps the
  # row and the parent's id is NULL. A loaded association can still answer
  # the deleted parent; a fresh read cannot.
  gone = shelf.create!(label: "gone")
  child = parcel.create!(shelf: gone, keeper: held, label: "joined")
  cached_parent = parcel.find(child.id).shelf
  gone.delete
  seen = check.observing do
    on_has_many = tried.(stocked.parcels, parcel, association: :keeper, column: :label)
    on_through = tried.(stocked.tags, tag, association: :parcel, column: :description)
    {
      inner: parcel.joins(:shelf).where(id: child.id).none?,
      left: parcel.left_joins(:shelf).where(id: child.id).exists?,
      outer: parcel.left_outer_joins(:shelf).where(id: child.id).exists?,
      alias_method: ActiveRecord::Relation.instance_method(:left_joins).original_name == :left_outer_joins,
      distinct: parcel.left_outer_joins(:shelf).distinct.model == parcel,
      orphan_pluck: parcel.left_joins(:shelf).where(id: child.id).pluck("sigfactory_join_shelves.id") == [nil],
      cached: cached_parent&.id == gone.id,
      fresh: parcel.find(child.id).shelf.nil?,
      string_join: parcel.joins("LEFT OUTER JOIN sigfactory_join_shelves ON sigfactory_join_shelves.id = sigfactory_join_parcels.shelf_id")
        .where(id: child.id).exists?,
      # A through collection is a collection too, and must answer the same.
      **on_has_many.to_h { |name, value| [name.to_sym, value && on_through.fetch(name)] }
    }
  end
  check.holds("joins drop and keep the rows the members say") do
    %i[inner left outer alias_method distinct orphan_pluck cached fresh string_join].all? { seen.fetch(_1) }
  end
  check.saw(**seen)

  check.holds("includes keeps the model's rows, also of several associations and nested ones") do
    parcel.includes(:shelf).where(id: nested.id).to_a == [nested] &&
      parcel.includes(:shelf, { tags: :parcel }).where(id: nested.id).to_a == [nested]
  end
end

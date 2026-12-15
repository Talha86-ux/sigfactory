# frozen_string_literal: true

# Runs order and last on the bundle's own Active Record, on tables of its
# own in memory: on a model, on a relation, and on a has_many collection
# whose scope orders it. order takes a column as a Symbol, a hash of
# columns to a direction, an Arel.sql literal, and a plain String that
# names a column with a direction, and raises on any other direction or
# text. last follows the order, also on a loaded and a limited relation.
# It runs in the bundle that the conformances share, whose application
# gives Active Record.

require_relative "../../../conformance"

# The collection finds its class by name.
module SigfactoryOrderColumns; end

Contracts::Conformance.run("order_columns", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_order_shelves) { |t| t.string :name }
  check.table(:sigfactory_order_parcels) do |t|
    t.integer :shelf_id
    t.string :label
    t.integer :rank
  end
  parcel = SigfactoryOrderColumns.const_set(:Parcel, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_order_parcels" })
  shelf = SigfactoryOrderColumns.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_order_shelves"
    has_many :parcels, -> { order(:label, :id) }, class_name: "SigfactoryOrderColumns::Parcel", foreign_key: :shelf_id
  end)

  holder = shelf.create!(name: "front")
  records = [%w[nested 1], %w[batch 2], %w[batch 3]].map { |label, rank| parcel.create!(shelf_id: holder.id, label:, rank: rank.to_i) }
  collection = holder.parcels
  ids = records.map(&:id).sort
  ranked = ->(relation) { relation.map(&:rank) }

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("order and last are the ones of the locked files") do
    asc = parcel.order(:id)
    [[parcel.method(:order), "lib/active_record/querying.rb"],
      [asc.method(:order), "lib/active_record/relation/query_methods.rb"],
      [asc.method(:last), "lib/active_record/relation/finder_methods.rb"],
      [collection.method(:last), "lib/active_record/associations/collection_proxy.rb"],
      [Arel.method(:sql), "lib/arel.rb"]].all? { |method, path| method.source_location&.first == File.join(root, path) }
  end

  seen = check.observing do
    asc = parcel.order(:id, :label).where(id: ids)
    desc = parcel.order(id: :desc).where(id: ids)
    before = parcel.where(id: ids)
    ordered = before.order(:id)
    missing = parcel.order(:id).where(id: [])
    proxy = collection.order(:id).where(id: ids)
    associated = records.sort_by { [_1.label, _1.id] }.map(&:id)
    invalid_direction = begin
      parcel.order(id: :down)
      false
    rescue ArgumentError
      true
    end
    literal = Arel.sql("id DESC")
    bound = Arel.sql("id = ?", 1)
    refused = begin
      parcel.order("id; DROP TABLE x").to_a
      false
    rescue ActiveRecord::UnknownAttributeReference
      true
    end
    raw_sql = literal.instance_of?(Arel::Nodes::SqlLiteral) && literal.is_a?(String) && literal == "id DESC" &&
      Arel.sql("id DESC", retryable: true).instance_of?(Arel::Nodes::SqlLiteral) && Arel.sql(literal).equal?(literal) &&
      !bound.is_a?(Arel::Nodes::SqlLiteral) &&
      parcel.order(Arel.sql("id DESC")).where(id: ids).then { _1.model == parcel && _1.last.id == ids.first } &&
      collection.order(Arel.sql("id DESC")).then { _1.is_a?(ActiveRecord::Relation) && _1.model == parcel } &&
      parcel.order("id DESC").where(id: ids).last.id == ids.first &&
      parcel.order("id desc", "id").where(id: ids).last.id == ids.first && refused
    {
      model_identity: [asc, desc, ordered, proxy].all? { _1.is_a?(ActiveRecord::Relation) && _1.model == parcel },
      fresh_relation: !before.equal?(ordered) && before.order_values.empty? && ordered.order_values.any?,
      sorted_symbols: asc.last.id == ids.last && asc.last.instance_of?(parcel),
      sorted_directions: desc.last.id == ids.first,
      counted: asc.last(2).map(&:id) == ids.last(2) && desc.last(2).map(&:id) == ids.reverse.last(2),
      loaded: asc.load.last.id == ids.last && asc.last(2).map(&:id) == ids.last(2),
      limited: desc.limit(2).last.id == ids.reverse.first(2).last,
      empty: missing.last.nil? && missing.last(2).empty?,
      zero: desc.last(0).empty?,
      nil_argument: desc.last(nil).id == ids.first,
      collection: proxy.last(2).map(&:id) == associated.last(2) && collection.last.instance_of?(parcel),
      invalid_direction:,
      raw_sql:
    }
  end
  check.holds("order and last behave as the members say") { seen.values.all? }
  check.saw(**seen)

  by_rank = parcel.order(:rank).where(id: ids)
  inputs = {
    "last_empty" => -> { parcel.order(:rank).where(id: []).last&.rank || "none" },
    "last_one" => -> { by_rank.last.rank },
    "last_suffix" => -> { "[#{ranked.(by_rank.last(2)).join(', ')}]" },
    "last_zero" => -> { "[#{ranked.(by_rank.last(0)).join(', ')}]" },
    "last_past" => -> { "[#{ranked.(by_rank.last(5)).join(', ')}]" },
    "sql_plain" => -> { Arel.sql("id DESC").instance_of?(Arel::Nodes::SqlLiteral) ? "literal" : "bound" },
    "sql_kept" => -> { Arel.sql(Arel.sql("id DESC"), 1).instance_of?(Arel::Nodes::SqlLiteral) ? "literal" : "bound" },
    "sql_bound" => -> { Arel.sql("id = ?", 1).instance_of?(Arel::Nodes::SqlLiteral) ? "literal" : "bound" }
  }
  check.cases(inputs) do |_key, run|
    check.observing { run.call.to_s }
  end
end

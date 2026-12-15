# frozen_string_literal: true

# Runs where and create! on the bundle's own Active Record, on tables of
# its own in memory: a finite, an endless, and a cast range, a Set, a
# record and an association's record, Set, and nil, a range of times with
# either end open, and a hash under the table's own name, also negated.
# It runs in the bundle that the conformances share, whose application
# gives Active Record.

require_relative "../../../conformance"

# The association finds its class by name.
module SigfactoryQueryConditions; end

Contracts::Conformance.run("query_conditions", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_condition_shelves) { |t| t.string :name }
  check.table(:sigfactory_condition_parcels) do |t|
    t.integer :shelf_id
    t.string :label
    t.datetime :seen_at
  end
  shelf = SigfactoryQueryConditions.const_set(:Shelf, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_condition_shelves" })
  parcel = SigfactoryQueryConditions.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_condition_parcels"
    belongs_to :shelf, class_name: "SigfactoryQueryConditions::Shelf", optional: true
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("where and create! are the ones of the locked files") do
    [[parcel.method(:where), "lib/active_record/querying.rb"],
      [parcel.all.method(:where), "lib/active_record/relation/query_methods.rb"],
      [parcel.all.method(:exists?), "lib/active_record/relation/finder_methods.rb"],
      [parcel.method(:create!), "lib/active_record/persistence.rb"]].all? { |method, path| method.source_location&.first == File.join(root, path) }
  end

  shelf.has_many :parcels, class_name: "SigfactoryQueryConditions::Parcel", foreign_key: :shelf_id
  holder = shelf.create!(name: "front")
  other_shelf = shelf.create!(name: "back")
  single = parcel.create!(shelf: holder, label: "nested")
  batch = parcel.create!([{ shelf: holder, label: "first" }, { shelf: holder, label: "second" }])
  timed = parcel.create!(shelf: holder, label: "timed", seen_at: Time.utc(2025, 2, 1))
  check.holds("create! gives the record, and a list of records for a list") do
    single.instance_of?(parcel) && single.persisted? && batch.size == 2 && batch.all? { _1.instance_of?(parcel) && _1.persisted? }
  end

  seen = check.observing do
    last = parcel.maximum(:id)
    {
      range: parcel.where(id: single.id..single.id).ids == [single.id],
      outside: parcel.where(id: (last + 1)..(last + 1)).none?,
      endless: parcel.where(id: single.id..).ids.include?(single.id),
      set: parcel.where(id: Set[single.id]).ids == [single.id],
      empty_set: parcel.where(id: Set.new).none?,
      association: parcel.where(shelf: holder).ids.sort == parcel.where(shelf_id: holder.id).ids.sort,
      association_set: parcel.where(shelf: Set[holder]).ids.sort == parcel.where(shelf_id: holder.id).ids.sort,
      other_association: !parcel.where(shelf: other_shelf).ids.include?(single.id),
      nil_association: parcel.where(shelf: nil).none?,
      # A string range on an integer column is cast, so it is not the text.
      cast_range: !parcel.where(id: "a".."z").ids.include?(single.id),
      # A range of times on a datetime column binds its ends the same way,
      # with either end left open.
      time_range: parcel.where(seen_at: Time.utc(2025, 1, 31)..Time.utc(2025, 2, 2)).ids.include?(timed.id) &&
        !parcel.where(seen_at: ...Time.utc(2025, 2, 1)).ids.include?(timed.id) &&
        parcel.where(seen_at: Time.utc(2025, 1, 31)..).ids.include?(timed.id) &&
        parcel.where(seen_at: ..Time.utc(2025, 2, 1).in_time_zone("Tokyo")).ids.include?(timed.id),
      # Any value that answers id is replaced by its id first, so a record
      # matches its own id in an integer column.
      record_id: parcel.where(id: single).ids == [single.id] && parcel.where(shelf_id: holder).ids.include?(single.id),
      # A hash under the model's own table name holds that table's columns.
      table: parcel.where(sigfactory_condition_parcels: { label: "nested" }).ids == parcel.where(label: "nested").ids,
      negated_join: parcel.joins(:shelf).where.not(sigfactory_condition_shelves: { name: "back" }).ids.sort == parcel.where(shelf: holder).ids.sort,
      empty_scope: [parcel, parcel.where(label: "first"), holder.parcels].all? do |source|
        rows = source.none.none.where(id: single.id)
        rows.is_a?(ActiveRecord::Relation) && rows.model == parcel && rows.to_a.empty? && source.exists?
      end,
      duplicate: parcel.where(label: "first").then { |rows| rows.dup.then { |copy| !copy.equal?(rows) && copy.model == parcel && copy.ids == [batch.first.id] } },
      negated_table: parcel.where.not(sigfactory_condition_parcels: { label: "nested" }).ids.sort == parcel.where.not(label: "nested").ids.sort
    }
  end
  check.holds("where reads each value as the query record says") { seen.values.all? }
  check.saw(**seen)

  # first gives a record or nil with no count, and an Array of records
  # with one, on a relation that queries and on one already loaded.
  check.holds("first gives a record or nil, or an Array of records for a count") do
    found = parcel.where(label: "first")
    none = parcel.where(label: "missing")
    loaded = parcel.where(label: %w[first second]).order(:id).load
    found.first == batch.first && none.first.nil? && none.load.first.nil? &&
      found.first(2).then { _1.is_a?(Array) && _1 == [batch.first] } && none.first(2) == [] && found.first(0) == [] &&
      loaded.first == batch.first && loaded.first(5).then { _1.is_a?(Array) && _1 == batch } && loaded.first(0) == []
  end

  # find_signed gives the record of a signed id with its purpose, on the
  # class and on a relation, and nil for another purpose, a bad id, or a
  # row the relation leaves out.
  check.holds("find_signed gives a record for its signed id and purpose, else nil") do
    record = batch.last
    token = record.signed_id(purpose: :share)
    parcel.find_signed(token, purpose: :share) == record && parcel.where(label: "second").find_signed(token, purpose: :share) == record &&
      parcel.where(label: "missing").find_signed(token, purpose: :share).nil? &&
      parcel.find_signed(token, purpose: :other).nil? && parcel.find_signed("not a signed id").nil? && parcel.find_signed(token).nil?
  end

  check.holds("a required finder takes no count and raises on an empty relation") do
    %i[first! last! take!].all? do |name|
      found = parcel.where(id: batch.first.id)
      empty = parcel.where(id: [])
      found.method(name).arity.zero? && found.public_send(name) == batch.first &&
        begin
          empty.public_send(name)
          false
        rescue ActiveRecord::RecordNotFound
          true
        end
    end
  end

  check.holds("or keeps the model, even when it copies the other relation") do
    left = parcel.where(id: batch.first.id)
    right = parcel.where(id: batch.last.id)
    both = left.or(right)
    copy = parcel.none.or(right)
    both.class == left.class && both.order(:id).to_a == batch &&
      copy.class == left.class && copy.to_a == [batch.last] && !copy.equal?(right)
  end

  check.holds("the relation answers exists?, count, limit, first!, and destroy_all as the members say") do
    found = parcel.where(label: "first")
    found.exists? == true && parcel.where(label: "missing").exists? == false && found.count == 1 &&
      parcel.limit(1).is_a?(ActiveRecord::Relation) && found.first! == batch.first &&
      found.destroy_all.then { _1.is_a?(Array) && _1.map(&:id) == [batch.first.id] } && !parcel.exists?(batch.first.id)
  end
end

# frozen_string_literal: true

# Reads, filters, writes, and deletes through a has_many through on the
# bundle's own Active Record, on tables of its own in memory: shelves
# that hold parcels, which hold tags. It sees the owner read only the
# tags of its own parcels, a filtered query of the association keep the
# target's model, create! refused with nothing written, and delete_all
# delete what a query of the association selects. It runs in the bundle
# that the conformances share, whose application gives Active Record.

require_relative "../../../conformance"

# The associations find their classes by name.
module SigfactoryThrough; end

Contracts::Conformance.run("through_associations", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_through_shelves)
  check.table(:sigfactory_through_parcels) do |t|
    t.integer :shelf_id
    t.string :label
  end
  check.table(:sigfactory_through_tags) do |t|
    t.integer :parcel_id
    t.string :description
  end
  scope = "SigfactoryThrough"
  tag = SigfactoryThrough.const_set(:Tag, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_through_tags"
    belongs_to :parcel, class_name: "#{scope}::Parcel", optional: true
  end)
  SigfactoryThrough.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_through_parcels"
    has_many :tags, class_name: "#{scope}::Tag"
  end)
  shelf = SigfactoryThrough.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_through_shelves"
    has_many :parcels, class_name: "#{scope}::Parcel"
    has_many :tags, through: :parcels
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("the through association is the one of the locked file") do
    ActiveRecord::Associations::HasManyThroughAssociation.instance_method(:save_through_record).source_location&.first ==
      File.join(root, "lib/active_record/associations/has_many_through_association.rb")
  end

  seen = check.observing do
    owner = shelf.create!
    selected = owner.parcels.create!(label: "selected")
    direct = selected.tags.create!(description: "chosen")
    shelf.create!.parcels.create!(label: "other").tags.create!(description: "chosen")
    empty = shelf.create!.tags.empty?
    result = owner.tags.where(description: "chosen").where.not(id: 0).limit(1)
    before = tag.count
    write_blocked = begin
      owner.tags.create!(description: "unsupported", parcel: selected)
      false
    rescue ActiveRecord::HasManyThroughCantAssociateThroughHasOneOrManyReflection
      tag.count == before
    end
    # A query of the association is a relation of the target, so
    # delete_all deletes the rows it selects with one statement and gives
    # their count.
    gone = selected.tags.create!(description: "gone")
    deleted = owner.tags.where(description: "gone").delete_all == 1 && !tag.exists?(gone.id) && tag.exists?(direct.id)
    { empty:, direct: owner.tags.first! == direct, filtered: result.first! == direct && result.model == tag,
      owner_filter: owner.tags.pluck(:id) == [direct.id], write_blocked:, deleted: }
  end
  check.holds("the association reads, refuses, and deletes the rows the readers say") { seen.values.all? }
  check.saw(**seen)
end

# frozen_string_literal: true

# Reads has_one on the bundle's own Active Record, on tables of its own in
# memory: an owner with no row reads nil, an owner reads its first row in
# the scope's order and not the last inserted one, and another owner
# reads its own. It runs in the bundle that the conformances share, whose
# application gives Active Record.

require_relative "../../../conformance"

# The associations find their classes by name.
module SigfactorySingular; end

Contracts::Conformance.run("singular_associations", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_singular_keepers)
  check.table(:sigfactory_singular_parcels) do |t|
    t.integer :keeper_id
    t.datetime :seen_at
  end
  scope = "SigfactorySingular"
  parcel = SigfactorySingular.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_singular_parcels"
    belongs_to :keeper, class_name: "#{scope}::Keeper", optional: true
  end)
  keeper = SigfactorySingular.const_set(:Keeper, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_singular_keepers"
    has_one :latest_parcel, -> { order(seen_at: :desc) }, class_name: "#{scope}::Parcel"
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("the has_one reader is the one of the locked file") do
    ActiveRecord::Associations::SingularAssociation.instance_method(:reader).source_location&.first ==
      File.join(root, "lib/active_record/associations/singular_association.rb")
  end

  seen = check.observing do
    owner = keeper.create!
    other = keeper.create!
    empty = owner.latest_parcel
    best = parcel.create!(keeper: owner, seen_at: Time.utc(2025, 1, 2))
    older = parcel.create!(keeper: owner, seen_at: Time.utc(2025, 1, 1))
    other_best = parcel.create!(keeper: other, seen_at: Time.utc(2025, 1, 3))
    {
      absent: empty.nil?,
      selected: owner.reload.latest_parcel == best,
      owner_filter: other.latest_parcel == other_best && owner.latest_parcel.keeper_id == owner.id,
      singular: owner.latest_parcel.instance_of?(parcel),
      not_last_inserted: owner.latest_parcel.id < older.id
    }
  end
  check.holds("the has_one reader reads the row the members say") { seen.values.all? }
  check.saw(**seen)
end

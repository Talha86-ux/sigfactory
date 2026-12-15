# frozen_string_literal: true

# Stores and reads polymorphic associations on the bundle's own Active
# Record, on tables of its own in memory: two owners with the same key,
# an owner of a subclass, a missing owner, an unknown tag, and an owner
# whose id is read with a type of its own. It runs in the bundle that the
# conformances share, whose application gives Active Record.

require_relative "../../../conformance"

# The associations find their classes by name.
module SigfactoryPolymorphic; end

Contracts::Conformance.run("polymorphic_associations", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_polymorphic_shelves) { |t| t.string :type }
  check.table(:sigfactory_polymorphic_keepers)
  check.table(:sigfactory_polymorphic_owners)
  check.table(:sigfactory_polymorphic_notes) do |t|
    t.integer :subject_id
    t.string :subject_type
  end
  scope = "SigfactoryPolymorphic"
  # An id read as a value of its own, as an identifier class reads it: it
  # is not an Integer, so the integer key column does not take it.
  key = SigfactoryPolymorphic.const_set(:Key, Data.define(:value))
  key_type = Class.new(ActiveModel::Type::Value) do
    define_method(:cast) { |value| value.nil? || value.is_a?(key) ? value : key.new(Integer(value)) }
    define_method(:serialize) { |value| value.is_a?(key) ? value.value : value }
    define_method(:deserialize) { |value| value.nil? ? nil : key.new(Integer(value)) }
  end
  note = SigfactoryPolymorphic.const_set(:Note, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_polymorphic_notes"
    belongs_to :subject, polymorphic: true, optional: true
  end)
  shelf = SigfactoryPolymorphic.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_polymorphic_shelves"
    has_many :notes, as: :subject, class_name: "#{scope}::Note"
  end)
  special = SigfactoryPolymorphic.const_set(:SpecialShelf, Class.new(shelf))
  keeper = SigfactoryPolymorphic.const_set(:Keeper, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_polymorphic_keepers"
    has_many :notes, as: :subject, class_name: "#{scope}::Note"
  end)
  owner = SigfactoryPolymorphic.const_set(:Owner, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_polymorphic_owners"
    attribute :id, key_type.new
    has_many :notes, as: :subject, class_name: "#{scope}::Note"
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("the polymorphic reader is the one of the locked file") do
    ActiveRecord::Associations::BelongsToPolymorphicAssociation.instance_method(:klass).source_location&.first ==
      File.join(root, "lib/active_record/associations/belongs_to_polymorphic_association.rb")
  end

  seen = check.observing do
    stocked = shelf.create!
    held = keeper.create!
    direct = note.create!(subject: stocked)
    unrelated = note.create!(subject: held)
    sti = note.create!(subject: special.create!)
    missing = note.new(subject_type: keeper.polymorphic_name, subject_id: keeper.maximum(:id) + 1)
    typed = owner.create!
    raw = note.create!(subject_type: owner.polymorphic_name, subject_id: typed.id.value)
    unknown_tag_raises = begin
      note.new(subject_type: "MissingPolymorphicModel", subject_id: 1).subject
      false
    rescue NameError => error
      error.name == :MissingPolymorphicModel
    end
    {
      same_numeric_key: direct.subject_id == unrelated.subject_id,
      inverse_separates_tags: stocked.notes.map(&:id) == [direct.id],
      target_without_inverse: unrelated.reload.subject == held,
      sti_stores_base_tag: sti.subject_type == shelf.polymorphic_name && sti.reload.subject.instance_of?(special),
      missing_target: note.new.subject.nil? && missing.subject.nil?,
      unknown_tag_raises:,
      typed_key_forward: raw.reload.subject == typed,
      typed_key_inverse_misses: typed.notes.empty?,
      typed_key_assignment_missing: note.new(subject: typed).subject_id.nil?
    }
  end
  check.holds("the associations read the rows the readers say") { seen.values.all? }
  check.saw(**seen)
end

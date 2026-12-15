# frozen_string_literal: true

# Runs the application's identifier codec (app/models/typed_id.rb) on the
# bundle's own Active Record, on tables of its own in memory. It sees that
# a record's id and a foreign key decode to the identifier of their own
# table, that a number and a digit string cast to it, that an identifier
# of another table is refused, that where and find_by take the
# identifier, and that a collection's id reader gives the identifiers,
# with nil for a record that is not saved. It hands the contract what it
# saw and the digest of the codec it ran, which the contract compares
# with the application's own file. It runs in the bundle that the
# conformances share, whose application defines the codec.

require_relative "../../../conformance"

Contracts::Conformance.run("typed_ids", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_typed_id_owners)
  check.table(:sigfactory_typed_id_items) { |t| t.integer :owner_id, null: false }
  # The association finds its class by name, so the classes are constants.
  space = Object.const_set(:SigfactoryTypedIds, Module.new)
  owner_class = space.const_set(:Owner, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_typed_id_owners"
    const_set(:Id, Class.new(TypedId))
    attribute :id, self::Id.type
    has_many :objects, class_name: "SigfactoryTypedIds::Item", foreign_key: :owner_id
  end)
  item_class = space.const_set(:Item, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_typed_id_items"
    const_set(:Id, Class.new(TypedId))
    attribute :id, self::Id.type
    attribute :owner_id, owner_class::Id.type
    belongs_to :owner, class_name: "SigfactoryTypedIds::Owner"
  end)
  rejected = lambda do |&run|
    run.call
    false
  rescue TypeError
    true
  end

  owner = owner_class.create!
  item = owner.objects.create!
  id = item.id
  foreign = item.reload.owner_id
  check.holds("a record's id and its foreign key decode to the identifiers of their own tables") do
    owner.id.instance_of?(owner_class::Id) && id.instance_of?(item_class::Id) && foreign.instance_of?(owner_class::Id) &&
      foreign == owner.id && id.value.is_a?(Integer) && foreign.value.is_a?(Integer)
  end
  check.holds("a new record has no id and no foreign key") { item_class.new.id.nil? && item_class.new.owner_id.nil? }
  codec = item_class.type_for_attribute("owner_id")
  check.holds("a number and a digit string cast to the identifier, and the codec writes its number") do
    [codec.cast(foreign.value), codec.cast(foreign.value.to_s)] == [foreign, foreign] && codec.cast("invalid").nil? &&
      codec.cast("-2").nil? && codec.cast(nil).nil? && codec.serialize(foreign) == foreign.value
  end
  found = check.observing { item_class.where(owner_id: [foreign]).pluck(:owner_id) }
  check.holds("where and find_by take the identifier") { found == [foreign] && item_class.find_by!(owner_id: foreign) == item }
  selected = check.observing { owner.reload.object_ids }
  check.holds("a collection's id reader gives the identifiers") { selected == [id] }
  owner.objects.load
  owner.objects.build
  unsaved = check.observing { owner.object_ids }
  check.holds("a loaded collection's id reader gives nil for a record that is not saved") { unsaved == [id, nil] }
  refused = [rejected.call { codec.cast(id) }, rejected.call { item_class.where(owner_id: id).to_a }]
  check.holds("an identifier of another table is refused") { refused == [true, true] }

  shown = { id:, foreign:, found:, selected:, unsaved: }.transform_values do |value|
    (value.is_a?(Array) ? value : [value]).map { |entry| entry.nil? ? nil : { class: entry.class.name, value: entry.value } }
  end
  source = TypedId.instance_method(:initialize).source_location.first
  check.saw(**shown, rejected: refused, invalid_nil: true, codec: Digest::SHA256.file(source).hexdigest)
end

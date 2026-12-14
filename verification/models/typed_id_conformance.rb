# frozen_string_literal: true

require "digest"
require "json"
require_relative "../../test/fixture/shop/config/environment"

module TypedIdConformance
  class Owner < ActiveRecord::Base
    self.table_name = "conformance_id_owners"
    Id = Class.new(TypedId)
    attribute :id, Id.type
    has_many :objects, class_name: "TypedIdConformance::Item", foreign_key: :owner_id
  end

  class Item < ActiveRecord::Base
    self.table_name = "conformance_id_objects"
    Id = Class.new(TypedId)
    attribute :id, Id.type
    attribute :owner_id, Owner::Id.type
    belongs_to :owner, class_name: "TypedIdConformance::Owner"
  end

  def self.rejected?
    yield
    false
  rescue TypeError
    true
  end

  def self.run
    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define do
      create_table :conformance_id_owners
      create_table :conformance_id_objects do |table|
        table.integer :owner_id, null: false
      end
    end
    owner = Owner.create!
    item = owner.objects.create!
    id = item.id
    foreign = item.reload.owner_id
    raise "Unexpected identifier decoding" unless owner.id.instance_of?(Owner::Id) && id.instance_of?(Item::Id) &&
      foreign.instance_of?(Owner::Id) && foreign == owner.id && id.value.is_a?(Integer) && foreign.value.is_a?(Integer) &&
      Item.new.id.nil? && Item.new.owner_id.nil?

    codec = Item.type_for_attribute("owner_id")
    cast = [codec.cast(foreign.value), codec.cast(foreign.value.to_s)]
    raise "Unexpected primitive casts" unless cast == [foreign, foreign] && codec.cast("invalid").nil? &&
      codec.cast("-2").nil? && codec.cast(nil).nil? && codec.serialize(foreign) == foreign.value
    found = Item.where(owner_id: [foreign]).pluck(:owner_id)
    raise "Unexpected typed lookup" unless found == [foreign] && Item.find_by!(owner_id: foreign) == item
    selected = owner.reload.object_ids
    raise "Unexpected identifier list" unless selected == [id]
    owner.objects.load
    owner.objects.build
    unsaved = owner.object_ids
    raise "Expected a nil identifier in the loaded target" unless unsaved == [id, nil]

    rejected = [rejected? { codec.cast(id) }, rejected? { Item.where(owner_id: id).to_a }]
    raise "Cross-model identifier escaped validation" unless rejected == [true, true]
    { id:, foreign:, found:, selected:, unsaved: }.transform_values do |value|
      values = value.is_a?(Array) ? value : [value]
      values.map { |entry| entry.nil? ? nil : { class: entry.class.name, value: entry.value } }
    end.merge(rejected:, invalid_nil: true)
  end
end

if $PROGRAM_NAME == __FILE__
  plan = JSON.parse(File.read(ARGV.fetch(0)))
  if plan["unresolved"]
    puts JSON.pretty_generate(plan)
  else
    codec = TypedId.instance_method(:initialize).source_location.first
    matched = Digest::SHA256.file(codec).hexdigest == plan.fetch("codec") && plan.fetch("sources").all? do |path, row|
      gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
      gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
    end
    result = matched ? TypedIdConformance.run.merge(plan) : { unresolved: "identifier codec source differs from the conformance" }
    puts JSON.pretty_generate(result)
  end
end

# frozen_string_literal: true

# Stores and reads enums on the bundle's own Active Record, on tables of
# its own in memory: a string enum of codes, an integer enum of a list,
# and an integer enum whose labels share a code and have a negative one.
# It sees a label go in as its code and come back as the label, a stored
# value that no label has read as nil, a label kept on an assigned
# record, and the inputs a writer takes and refuses. It runs in the
# bundle that the conformances share, whose application gives Active
# Record.

require_relative "../../../conformance"

# The associations find their classes by name.
module SigfactoryEnumMembers; end

Contracts::Conformance.run("enum_members", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_enum_shelves)
  check.table(:sigfactory_enum_parcels) do |t|
    t.integer :shelf_id
    t.string :phase
    t.integer :stage
    t.integer :delivery
  end
  scope = "SigfactoryEnumMembers"
  parcel = SigfactoryEnumMembers.const_set(:Parcel, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_enum_parcels"
    belongs_to :shelf, class_name: "#{scope}::Shelf", optional: true
    enum :phase, { ready: "r", packed: "p" }, default: "ready"
    enum :stage, %i[queued dispatched], default: :queued
    enum :delivery, { first_stop: 20, final_stop: 20, recalled: -4 }
  end)
  shelf = SigfactoryEnumMembers.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_enum_shelves"
    has_many :parcels, class_name: "#{scope}::Parcel"
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  check.holds("enum is the one of the locked file") do
    parcel.method(:enum).source_location&.first == File.join(root, "lib/active_record/enum.rb")
  end

  seen = check.observing do
    home = shelf.create!
    nested = home.parcels.create!
    single = parcel.create!(shelf: home)
    # A string enum: the default label, its code in the table, a query by
    # labels, and a stored value that no label has.
    ready = nested.reload.phase
    nested.update!(phase: :packed)
    encoded = nested.read_attribute_before_type_cast("phase")
    string_round_trip = ready == "ready" && encoded == "p" && nested.reload.phase == "packed" &&
      parcel.where(id: nested.id, phase: ["packed", :ready]).pluck(:phase) == ["packed"]
    parcel.where(id: single.id).update_all(phase: "legacy")
    string_legacy = parcel.where(phase: :legacy).pluck(:phase) == [nil] && single.reload.phase.nil?
    # An integer enum of a list: the default label, its position in the
    # table, a query by a code and a label, and a stored value that no
    # label has.
    queued = nested.stage
    nested.update!(stage: :dispatched)
    integer_query = queued == "queued" && nested.read_attribute_before_type_cast("stage") == 1 &&
      nested.reload.stage == "dispatched" && parcel.where(id: nested.id, stage: [0, :dispatched]).pluck(:stage) == ["dispatched"]
    parcel.where(id: single.id).update_all(stage: 99)
    integer_legacy = parcel.where(id: single.id, stage: 99).pluck(:stage) == [nil] && single.reload.stage.nil?
    # Two labels with one code: the assigned label stays until the record
    # is read again, which gives the first label of the code.
    nested.delivery = :final_stop
    assigned = nested.delivery
    nested.save!
    shared_code = assigned == "final_stop" && nested.read_attribute_before_type_cast("delivery") == 20 &&
      nested.reload.delivery == "first_stop" && parcel.where(id: nested.id, delivery: :final_stop).pluck(:delivery) == ["first_stop"]
    loaded = home.parcels.reload
    member = loaded.to_a.find { _1.id == nested.id }
    member.delivery = :final_stop
    loaded_label = loaded.pluck(:delivery).include?("final_stop") && member.delivery == "final_stop"
    nested.update!(delivery: :recalled)
    negative_code = nested.read_attribute_before_type_cast("delivery") == -4 && nested.reload.delivery == "recalled"
    # A label string, its symbol, and the stored code are different inputs
    # and the same label on the way out. Nil clears a nullable enum. A
    # symbol or a decimal string that is not a label is refused.
    nested.phase = "packed"
    nested.save!
    label_string = nested.reload.phase == "packed" && nested.read_attribute_before_type_cast("phase") == "p"
    nested.phase = :ready
    nested.save!
    label_symbol = nested.reload.phase == "ready" && nested.read_attribute_before_type_cast("phase") == "r"
    nested.phase = "r"
    nested.save!
    stored_code = nested.reload.phase == "ready" && nested.read_attribute_before_type_cast("phase") == "r"
    nested.delivery = nil
    nested.save!
    cleared = nested.reload.delivery.nil?
    refused = lambda do |&assign|
      assign.call
      false
    rescue ArgumentError
      true
    end
    refused_symbol = refused.call { nested.phase = :missing_label }
    refused_code = refused.call { nested.stage = "1" }
    { string_round_trip:, string_legacy:, integer_query:, integer_legacy:, shared_code:, loaded_label:, negative_code:,
      label_string:, label_symbol:, stored_code:, cleared:, refused_symbol:, refused_code: }
  end
  check.holds("the enums read and take the values the members say") { seen.values.all? }
  check.saw(**seen)
end

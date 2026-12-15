# frozen_string_literal: true

# Finds records by String ids on the bundle's own Active Record, on a
# table of its own in memory with the implicit id. It sees that a numeric
# String finds the record its Integer finds: on the model (the cached
# statement), on a relation (where on the key), through a collection,
# loaded and not, with several ids, with find_by, and with where. It sees
# that a String that is not a number, and one out of the key's range,
# find no row: find raises RecordNotFound, find_by gives nil, and where
# gives an empty relation. It hands the contract what held. It runs in
# the bundle that the conformances share, whose application gives Active
# Record.

require_relative "../../../conformance"

Contracts::Conformance.run("integer_keys", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_key_shelves) { |t| t.string :label }
  check.table(:sigfactory_key_boxes) do |t|
    t.bigint :sigfactory_key_shelf_id
    t.string :label
  end
  # The association finds its class by name, so the classes are constants.
  space = Module.new
  Object.const_set(:SigfactoryIntegerKeys, space)
  shelf = space.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_key_shelves"
    has_many :boxes, class_name: "SigfactoryIntegerKeys::Box", foreign_key: :sigfactory_key_shelf_id, inverse_of: :shelf
  end)
  box = space.const_set(:Box, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_key_boxes"
    belongs_to :shelf, class_name: "SigfactoryIntegerKeys::Shelf", foreign_key: :sigfactory_key_shelf_id, inverse_of: :boxes
  end)

  check.holds("the key of the made-up model is an integer id") { box.primary_key == "id" && box.type_for_attribute("id").type == :integer }

  check.observing do
    home = shelf.create!(label: "home")
    small, large = %w[small large].map { box.create!(shelf: home, label: _1) }
    text = ->(record) { record.id.to_s }
    missing = ->(&block) do
      block.call
      false
    rescue ActiveRecord::RecordNotFound
      true
    end
    held = []
    check.holds("the model's find takes a numeric String and gives the record") { box.find(text.(large)) == large }
    held << "model"
    check.holds("a relation's find takes a numeric String and gives the record") { box.where(label: "large").find(text.(large)) == large }
    held << "relation"
    check.holds("a collection's find takes a numeric String and gives the record") { shelf.find(home.id).boxes.find(text.(small)) == small }
    held << "collection"
    check.holds("a loaded collection's find takes a numeric String and gives the record") do
      loaded = shelf.find(home.id).boxes.tap(&:load)
      loaded.find(text.(small)) == small
    end
    held << "loaded"
    check.holds("find takes several numeric Strings, and a list of them, and gives the records") do
      box.find(text.(small), text.(large)) == [small, large] && box.find([text.(large), text.(small)]) == [large, small] &&
        box.order(:label).find([text.(small), text.(large)]).sort_by(&:id) == [small, large]
    end
    held << "several"
    check.holds("find_by takes a numeric String on the key and gives the record, or nil") do
      box.find_by(id: text.(small)) == small && box.where(label: "small").find_by(id: text.(large)).nil?
    end
    held << "find_by"
    check.holds("where takes numeric Strings on the key, one and a list") do
      box.where(id: text.(small)).to_a == [small] && box.where(id: [text.(small), text.(large)]).order(:id).to_a == [small, large]
    end
    held << "where"
    check.holds("a String that is not a number finds no row") do
      missing.() { box.find("small") } && missing.() { box.where(label: "small").find("small") } &&
        box.find_by(id: "small").nil? && box.where(id: "small").to_a.empty? && box.where(id: %w[small large]).to_a.empty?
    end
    held << "missing"
    check.holds("a String out of the key's range finds no row") do
      far = "9" * 30
      missing.() { box.find(far) } && box.find_by(id: far).nil? && box.where(id: far).to_a.empty?
    end
    held << "out_of_range"
    check.saw(**held.to_h { [_1.to_sym, true] })
  end
end

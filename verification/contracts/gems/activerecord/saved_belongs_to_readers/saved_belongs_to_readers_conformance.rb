# frozen_string_literal: true

# Reads a belongs_to reader on the bundle's own Active Record, on tables
# of its own in memory: a key column that is NOT NULL with a foreign key
# to the target's table. It sees that a record from `new` gives nil, that
# the database refuses a row with no key, a key that names no target, and
# the delete of a target that a row points at, and that a saved record
# and a loaded record give the target, with `optional: true` too. It also
# sees why the contract leaves out a target with a default scope: there a
# loaded record can give nil. It runs in the bundle that the conformances
# share, whose application gives Active Record.

require_relative "../../../conformance"

Contracts::Conformance.run("saved_belongs_to_readers", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_holders) { |t| t.boolean :hidden, null: false, default: false }
  check.table(:sigfactory_slips) do |t|
    t.bigint :sigfactory_holder_id, null: false
    t.foreign_key :sigfactory_holders
  end
  # The association finds its class by name, so the classes are constants.
  space = Module.new
  Object.const_set(:SigfactorySavedBelongsTo, space)
  holder = space.const_set(:Holder, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_holders" })
  space.const_set(:HiddenHolder, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_holders"
    default_scope { where(hidden: false) }
  end)
  slip = space.const_set(:Slip, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_slips"
    belongs_to :sigfactory_holder, class_name: "SigfactorySavedBelongsTo::Holder"
  end)
  loose = space.const_set(:LooseSlip, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_slips"
    belongs_to :sigfactory_holder, class_name: "SigfactorySavedBelongsTo::Holder", optional: true
  end)
  scoped = space.const_set(:ScopedSlip, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_slips"
    belongs_to :sigfactory_holder, class_name: "SigfactorySavedBelongsTo::HiddenHolder"
  end)
  refused = lambda do |error, &action|
    action.call
    false
  rescue error
    true
  end

  check.observing do
    check.holds("a record from new gives nil") { slip.new.sigfactory_holder.nil? && loose.new.sigfactory_holder.nil? }
    check.holds("the database refuses a row with no key") do
      refused.call(ActiveRecord::NotNullViolation) { slip.new.save(validate: false) }
    end
    check.holds("the database refuses a key that names no target") do
      refused.call(ActiveRecord::InvalidForeignKey) { slip.new(sigfactory_holder_id: holder.maximum(:id).to_i + 1).save(validate: false) }
    end
    owner = holder.create!
    saved = slip.create!(sigfactory_holder: owner)
    check.holds("the database refuses the delete of a target that a row points at") do
      refused.call(ActiveRecord::InvalidForeignKey) { holder.where(id: owner.id).delete_all }
    end
    given = [saved, slip.find(saved.id), slip.where(id: saved.id).first, loose.find(saved.id), loose.where(id: saved.id).first]
    check.holds("a saved record and a loaded record give the target") { given.all? { _1.sigfactory_holder == owner } }
    holder.where(id: owner.id).update_all(hidden: true)
    check.holds("a default scope on the target can hide it from a loaded record") { scoped.find(saved.id).sigfactory_holder.nil? }
    check.saw(guards: %w[not_null foreign_key])
  end
end

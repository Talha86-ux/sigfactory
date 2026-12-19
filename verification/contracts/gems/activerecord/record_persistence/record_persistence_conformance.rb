# frozen_string_literal: true

# Runs the methods that write a record's attributes on the bundle's own
# Active Record, on a table of its own in memory: update gives true, and
# false where a validation fails; update! gives true, and raises where a
# validation fails; assign_attributes changes the attributes in memory;
# update_columns and update_column give true for the row they write, and
# false where no row is left to write; increment, decrement, and toggle
# give the record itself, increment! and decrement! give it too, with
# touch and without; toggle! gives true; save gives true and false,
# save! true or a raise, and true for a suppressed class; and save,
# save!, update, update!, and toggle! give nil and write nothing where an
# after_update callback raises ActiveRecord::Rollback. It also checks
# that a record answers each with the def of the locked files, and that
# save and save! run Suppressor, Transactions, Validations, and
# Persistence, in that order. It runs in the bundle
# that the conformances share, whose application gives Active Record.

require_relative "../../../conformance"

Contracts::Conformance.run("record_persistence", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_persisted_records) do |t|
    t.string :label
    t.integer :count, default: 0, null: false
    t.boolean :open, default: false, null: false
    t.timestamps
  end
  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_persisted_records"
    def self.name = "SigfactoryPersistedRecord"
    validates :label, presence: true
  end

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  persistence = File.join(root, "lib/active_record/persistence.rb")
  callbacks = File.join(root, "lib/active_record/callbacks.rb")
  suppressor = File.join(root, "lib/active_record/suppressor.rb")
  assignment = File.join(Gem.loaded_specs.fetch("activemodel").full_gem_path, "lib/active_model/attribute_assignment.rb")
  answered = {
    update: [ActiveRecord::Persistence, persistence], update!: [ActiveRecord::Persistence, persistence],
    assign_attributes: [ActiveModel::AttributeAssignment, assignment],
    update_columns: [ActiveRecord::Persistence, persistence], update_column: [ActiveRecord::Persistence, persistence],
    increment: [ActiveRecord::Persistence, persistence], decrement: [ActiveRecord::Persistence, persistence],
    toggle: [ActiveRecord::Persistence, persistence], toggle!: [ActiveRecord::Persistence, persistence],
    increment!: [ActiveRecord::Callbacks, callbacks], decrement!: [ActiveRecord::Persistence, persistence],
    save: [ActiveRecord::Suppressor, suppressor], save!: [ActiveRecord::Suppressor, suppressor],
    destroy!: [ActiveRecord::Persistence, persistence]
  }
  answered.each do |name, (owner, file)|
    check.holds("a record answers #{name} with #{owner} of the locked file") do
      method = record.instance_method(name)
      method.owner == owner && method.source_location&.first == file
    end
  end

  chain = [ActiveRecord::Suppressor, ActiveRecord::Transactions, ActiveRecord::Validations, ActiveRecord::Persistence]
  %i[save save!].each do |name|
    check.holds("#{name} runs Suppressor, Transactions, Validations, and Persistence") do
      method = record.instance_method(name)
      owners = []
      while method
        owners << method.owner
        method = method.super_method
      end
      owners == chain
    end
  end

check.holds("destroy runs Transactions, Callbacks, and Persistence") do
  method = record.instance_method(:destroy)
  owners = []
  while method
    owners << method.owner
    method = method.super_method
  end
  owners == [ActiveRecord::Transactions, ActiveRecord::Callbacks, ActiveRecord::Persistence]
end

check.observing do
    kept = record.create!(label: "kept")
    check.holds("update gives true where the record saves") { kept.update(label: "renamed") == true && kept.reload.label == "renamed" }
    check.holds("update gives false where a validation fails") { kept.update(label: "") == false && kept.reload.label == "renamed" }
    check.holds("update! gives true where the record saves") { kept.update!(label: "again") == true }
    check.holds("update! raises where a validation fails") do
      kept.update!(label: "")
      false
    rescue ActiveRecord::RecordInvalid
      kept.reload.label == "again"
    end
    check.holds("assign_attributes changes the record in memory only") do
      kept.assign_attributes(label: "assigned")
      kept.label == "assigned" && kept.changed? && kept.reload.label == "again"
    end
    check.holds("update_columns and update_column give true for the row they write") do
      kept.update_columns(label: "columns") == true && kept.update_column(:label, "column") == true && kept.reload.label == "column"
    end
    check.holds("increment, decrement, and toggle give the record itself") do
      kept.increment(:count).equal?(kept) && kept.decrement(:count, 2).equal?(kept) && kept.toggle(:open).equal?(kept) &&
        kept.count == -1 && kept.open == true
    end
    kept.reload
    check.holds("increment! and decrement! give the record itself, with touch and without") do
      kept.increment!(:count).equal?(kept) && kept.increment!(:count, 3, touch: true).equal?(kept) &&
        kept.decrement!(:count).equal?(kept) && kept.decrement!(:count, 1, touch: true).equal?(kept) && kept.reload.count == 2
    end
    check.holds("toggle! gives true, and saves past a failing validation") do
      kept.update_column(:label, "")
      kept.toggle!(:open) == true && kept.reload.open == true
    end
    check.holds("save gives true where the record saves, and false where a validation fails") do
      fresh = record.new(label: "fresh")
      fresh.save == true && record.new(label: "").save == false
    end
    check.holds("save! gives true where the record saves, and raises where a validation fails") do
      record.new(label: "bang").save! == true && (record.new(label: "").save! && false)
    rescue ActiveRecord::RecordInvalid
      true
    end
    check.holds("save and save! give true for a suppressed class") do
      record.suppress { record.new(label: "").save == true && record.new(label: "").save! == true }
    end
    rolled = Class.new(ActiveRecord::Base) do
      self.table_name = "sigfactory_persisted_records"
      def self.name = "SigfactoryRolledRecord"
      after_update { raise ActiveRecord::Rollback }
    end
    check.holds("save, save!, update, update!, and toggle! give nil where a callback raises ActiveRecord::Rollback") do
      held = rolled.create!(label: "held")
      held.label = "moved"
      results = [held.save, held.save!, held.update(label: "x"), held.update!(label: "y"), held.toggle!(:open)]
      results.all?(&:nil?) && rolled.find(held.id).label == "held" && rolled.find(held.id).open == false
    end
check.holds("destroy! gives the record itself, frozen, and removes its row") do
  doomed = record.create!(label: "doomed")
  doomed.destroy!.equal?(doomed) && doomed.frozen? && !record.exists?(doomed.id)
end
# A callback that halts, and one that raises ActiveRecord::Rollback,
# make destroy false or nil, so destroy! raises and the row stays.
undestroyed = [["SigfactoryHaltedRecord", :before_destroy, -> { throw :abort }],
               ["SigfactoryUndestroyedRecord", :after_destroy, -> { raise ActiveRecord::Rollback }]].map do |name, kind, body|
  Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_persisted_records"
    define_singleton_method(:name) { name }
    public_send(kind, &body)
  end
end
check.holds("destroy! raises and keeps the row where a callback halts or raises ActiveRecord::Rollback") do
  undestroyed.all? do |model|
    kept_row = model.create!(label: "kept row")
    kept_row.destroy!
    false
  rescue ActiveRecord::RecordNotDestroyed
    model.exists?(kept_row.id)
  end
end
again = Class.new(ActiveRecord::Base) do
  self.table_name = "sigfactory_persisted_records"
  def self.name = "SigfactoryAgainRecord"
  attr_accessor :inner
  before_destroy { self.inner = destroy! }
end
check.holds("a destroy! that the record's own destroy callbacks run gives true") do
  twice = again.create!(label: "twice")
  twice.destroy!.equal?(twice) && twice.inner == true
end
check.holds("update_columns and update_column give false where no row is left") do
      gone = record.create!(label: "gone")
      record.where(id: gone.id).delete_all
      gone.update_columns(label: "x") == false && gone.update_column(:label, "y") == false
    end
  end
end

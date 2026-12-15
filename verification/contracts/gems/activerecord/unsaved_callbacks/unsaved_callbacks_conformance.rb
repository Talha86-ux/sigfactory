# frozen_string_literal: true

# Saves, updates, and loads a record on the bundle's own Active Record,
# on a table of its own in memory, with a callback of each kind. Each
# callback writes down, as it runs, whether the record is new and what
# the table holds for it. It sees that the validate, validation, save,
# create, and update callbacks before the write, and the initialize
# callbacks of `new`, run while the row is not written yet or holds the
# values from before; and that the callbacks after the write see the
# row. It hands the contract the chains and kinds that ran before the
# write. It runs in the bundle that the conformances share, whose
# application gives Active Record.

require_relative "../../../conformance"

Contracts::Conformance.run("unsaved_callbacks", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_unsaved_records) do |t|
    t.string :label
  end
  log = []
  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_unsaved_records"
    def self.name = "UnsavedRecord"

    # What the row holds for the record now: nil when there is no row.
    define_method(:stored) { self.class.unscoped.where(id: id).pick(:label) if id }
    define_method(:note) { |hook| log << [hook, new_record?, stored, label] }

    validate { note(%w[validate before]) }
    before_validation { note(%w[validation before]) }
    after_validation { note(%w[validation after]) }
    before_save { note(%w[save before]) }
    around_save { |_, block| note(%w[save around]) && block.call }
    before_create { note(%w[create before]) }
    around_create { |_, block| note(%w[create around]) && block.call }
    before_update { note(%w[update before]) }
    around_update { |_, block| note(%w[update around]) && block.call }
    after_initialize { note(%w[initialize after]) }
    after_save { note(%w[save after]) }
    after_create { note(%w[create after]) }
    after_update { note(%w[update after]) }
    after_commit { note(%w[commit after]) }
  end

  check.observing do
    fresh = record.new(label: "first")
    fresh.save!
    created = log.dup
    log.clear
    fresh.update!(label: "second")
    updated = log.dup
    log.clear
    record.find(fresh.id)
    loaded = log.dup

    # The callbacks that run before the row is written, as the contract
    # names them by chain and kind.
    before = [%w[validate before], %w[validation before], %w[validation after], %w[save before], %w[save around],
      %w[create before], %w[create around], %w[update before], %w[update around], %w[initialize after]]
    early = ->(rows) { rows.select { before.include?(_1.first) } }
    check.holds("the callbacks before the write of a new record see no row") do
      early.(created).map(&:first).uniq.sort == (before - [%w[update before], %w[update around]]).sort &&
        early.(created).all? { |_, new_record, stored, _| new_record && stored.nil? }
    end
    check.holds("the callbacks before the write of an update see the values from before") do
      early.(updated).any? && early.(updated).all? { |_, new_record, stored, label| !new_record && stored == "first" && label == "second" }
    end
    check.holds("the callbacks after the write see the row") do
      %w[save create commit].all? { |chain| created.any? { _1.first == [chain, "after"] && _1[2] == "first" } } &&
        updated.any? { _1.first == %w[update after] && _1[2] == "second" }
    end
    check.holds("the initialize callbacks run on a loaded record too, with its row") { loaded.map { _1.take(3) } == [[%w[initialize after], false, "second"]] }

    check.saw(chains: (early.(created) + early.(updated)).map(&:first).uniq.sort)
  end
end

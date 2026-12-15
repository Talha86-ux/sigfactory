# frozen_string_literal: true

# Runs Active Record column query predicates (`name?`) and dirty
# predicates (`name_changed?`, `name_previously_changed?`,
# `saved_change_to_name?`, `will_save_change_to_name?`) on the bundle's
# own Active Record, on tables of its own in memory. It runs in the
# bundle that the conformances share, whose application gives Active
# Record.

require_relative "../../../conformance"

Contracts::Conformance.run("column_predicates", database: :memory) do |check|
  check.table(:sigfactory_predicate_tallies) do |t|
    t.integer :marks_count
    t.string :label
    t.datetime :updated_at
  end

  tally_class = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_predicate_tallies"
    def self.name = "PredicateTally"
  end
  board_class = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_predicate_tallies"
    def self.name = "PredicateBoard"
    def marks_count = -1
  end

  dirty_record = tally_class.create!(marks_count: 1, label: "nested")
  dirty_record.marks_count = 2
  before_values = {
    changed: dirty_record.marks_count_changed?,
    changed_from: dirty_record.marks_count_changed?(from: 1),
    changed_to: dirty_record.marks_count_changed?(to: 3),
    will_save: dirty_record.will_save_change_to_marks_count?,
    will_save_both: dirty_record.will_save_change_to_marks_count?(from: 1, to: 2),
    updated_at_changed: dirty_record.updated_at_changed?
  }
  dirty_record.save!
  after_values = {
    changed: dirty_record.marks_count_changed?,
    previously_changed: dirty_record.marks_count_previously_changed?,
    previously_changed_from: dirty_record.marks_count_previously_changed?(from: 2),
    saved_change_to: dirty_record.saved_change_to_marks_count?,
    saved_change_to_opt: dirty_record.saved_change_to_marks_count?(to: 2),
    id_previously_changed: dirty_record.id_previously_changed?
  }

  check.holds("query predicate reads through a replaced reader and returns false for nil datetime") do
    board_class.new(marks_count: 3).marks_count? == true && tally_class.new.updated_at? == false
  end
  check.holds("dirty predicates with from:/to: options return booleans before and after save") do
    before_values.values == [true, true, false, true, true, false] &&
      after_values.values == [false, true, false, true, true, false] &&
      (before_values.values + after_values.values).all? { _1 == true || _1 == false }
  end

  inputs = {
    "query_absent" => -> { tally_class.new(marks_count: nil).marks_count? },
    "query_zero" => -> { tally_class.new(marks_count: 0).marks_count? },
    "query_nonzero" => -> { tally_class.new(marks_count: 2).marks_count? },
    "query_blank" => -> { tally_class.new(label: " ").label? },
    "query_text" => -> { tally_class.new(label: "nested").label? },
    "dirty_before_changed" => -> { before_values.fetch(:changed) },
    "dirty_before_will_save" => -> { before_values.fetch(:will_save) },
    "dirty_after_changed" => -> { after_values.fetch(:changed) },
    "dirty_after_previously_changed" => -> { after_values.fetch(:previously_changed) },
    "dirty_after_saved_change_to" => -> { after_values.fetch(:saved_change_to) }
  }

  check.cases(inputs) do |_key, run|
    check.observing { run.call.to_s }
  end
end

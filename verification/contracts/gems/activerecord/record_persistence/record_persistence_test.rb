# frozen_string_literal: true

# What the persistence contract gives the gem: the result of update,
# update!, assign_attributes, update_columns, update_column, and the
# increment, decrement, and toggle forms of a model's record, each with
# the registry entry of its name; it puts nothing on the pipeline's
# sheets.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "record_persistence"

class RecordPersistenceTest < Minitest::Test
  include Contracts::ContractCase

  # The gem gets one member a method, for the record of each model, with
  # the result its body gives and the registry entry that writes its
  # arguments.
  def test_the_gem_gets_the_results_for_each_model
    given = Contracts::RecordPersistence.gives
    names = %w[update update! assign_attributes update_columns update_column increment decrement toggle increment! decrement! toggle!]
    assert_equal (names + %w[save save! destroy!]).map { "%{model}##{_1}" }, given.map { _1.fetch(:method) }
    assert_equal names + [nil, nil, nil], given.map { _1.fetch(:registry) }
    assert(given.all? { _1.fetch(:expands) == "models" })
    results = %w[bool? true? void bool bool ::%{model} ::%{model} ::%{model} ::%{model} ::%{model} bool?].map { "(?) -> #{_1}" }
    assert_equal results + ["(**untyped) ?{ (untyped) -> untyped } -> bool?", "(**untyped) ?{ (untyped) -> untyped } -> true?", "() -> (::%{model} | true)"], given.map { _1.fetch(:type) }
    assert_equal "ActiveRecord::Callbacks", given.find { _1.fetch(:registry) == "increment!" }.fetch(:answered_by)
    assert_equal "ActiveModel::AttributeAssignment", given.find { _1.fetch(:registry) == "assign_attributes" }.fetch(:answered_by)
  end

  # update, update!, and toggle! give what save or save! gives, so each
  # stands on the def that answers save on a record, and falls with the
  # type of save where the app answers it with another.
  def test_the_methods_that_give_a_save_stand_on_the_def_that_answers_save
    given = Contracts::RecordPersistence.gives.to_h { [_1.fetch(:method).delete_prefix("%{model}#"), _1] }
    assert_equal "ActiveRecord::Suppressor", given.fetch("save").fetch(:answered_by)
    assert_equal "ActiveRecord::Suppressor", given.fetch("save!").fetch(:answered_by)
    %w[update toggle!].each { assert_includes given.fetch(_1).fetch(:by), "ActiveRecord::Suppressor#save" }
    assert_includes given.fetch("update!").fetch(:by), "ActiveRecord::Suppressor#save!"
  end

# destroy! gives what destroy gives where that is truthy: the record,
# or true where its own destroy callbacks run it again. It stands on
# each def of destroy on a record, and on the transaction wrapper.
def test_destroy_bang_gives_the_record_or_true
  given = Contracts::RecordPersistence.gives.find { _1.fetch(:method) == "%{model}#destroy!" }
  assert_equal "ActiveRecord::Persistence", given.fetch(:answered_by)
  assert_equal %w[ActiveRecord::Persistence#destroy! ActiveRecord::Transactions#destroy ActiveRecord::Callbacks#destroy ActiveRecord::Persistence#destroy
                  ActiveRecord::Core#freeze ActiveRecord::Transactions#with_transaction_returning_status], given.fetch(:by)
end

def test_it_writes_nothing_on_the_sheets
    text, report = written("record_persistence", text: "class ::Parcel\nend\n", sources: {}, seen: {})
    assert_equal "class ::Parcel\nend\n", text
    refute report.key?(:unresolved)
  end
end

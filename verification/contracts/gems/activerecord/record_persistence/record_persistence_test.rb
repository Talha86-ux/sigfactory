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
    assert_equal names.map { "%{model}##{_1}" }, given.map { _1.fetch(:method) }
    assert_equal names, given.map { _1.fetch(:registry) }
    assert(given.all? { _1.fetch(:expands) == "models" })
    assert_equal %w[bool true void bool bool ::%{model} ::%{model} ::%{model} ::%{model} ::%{model} bool].map { "(?) -> #{_1}" }, given.map { _1.fetch(:type) }
    assert_equal "ActiveRecord::Callbacks", given.find { _1.fetch(:registry) == "increment!" }.fetch(:answered_by)
    assert_equal "ActiveModel::AttributeAssignment", given.find { _1.fetch(:registry) == "assign_attributes" }.fetch(:answered_by)
  end

  def test_it_writes_nothing_on_the_sheets
    text, report = written("record_persistence", text: "class ::Parcel\nend\n", sources: {}, seen: {})
    assert_equal "class ::Parcel\nend\n", text
    refute report.key?(:unresolved)
  end
end

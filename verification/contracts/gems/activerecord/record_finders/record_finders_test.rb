# frozen_string_literal: true

# What the finder contract gives the gem: first, last, and take of the
# relation, the collection, and the model give one record of the model
# or nil, and with a count an Array of its records; it puts nothing on
# the pipeline's sheets.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "record_finders"

class RecordFindersTest < Minitest::Test
  include Contracts::ContractCase

  # The gem gets the types of the classes Active Record makes for each
  # model (the relation, the association relation, and the collection),
  # filled with every model, and of the model's own object, each
  # answered by the def that answers there.
  def test_the_gem_gets_the_types_for_each_model
    given, required = Contracts::RecordFinders.gives.partition { !_1.fetch(:method).end_with?("!") }
    methods = %w[first last take].flat_map do |name|
      ["%{model}::ActiveRecord_Relation##{name}", "%{model}::ActiveRecord_AssociationRelation##{name}", "%{model}::ActiveRecord_Associations_CollectionProxy##{name}",
       "%{model}::<<self##{name}"]
    end
    assert_equal methods.map { "#{_1}!" }, required.map { _1.fetch(:method) }
    assert(required.all? { _1.fetch(:expands) == "models" && _1.fetch(:type) == "() -> ::%{model}" })
    assert_equal ["ActiveRecord::FinderMethods", "ActiveRecord::FinderMethods", "ActiveRecord::FinderMethods", "ActiveRecord::Querying"] * 3,
                 required.map { _1.fetch(:answered_by) }
    assert_equal methods, given.map { _1.fetch(:method) }
    assert(given.all? { _1.fetch(:expands) == "models" && _1.fetch(:type) == "() -> ::%{model}? | (::Integer) -> ::Array[::%{model}]" })
    assert_equal ["ActiveRecord::FinderMethods", "ActiveRecord::FinderMethods", "ActiveRecord::FinderMethods", "ActiveRecord::Querying",
                  "ActiveRecord::FinderMethods", "ActiveRecord::FinderMethods", "ActiveRecord::Associations::CollectionProxy", "ActiveRecord::Querying",
                  "ActiveRecord::FinderMethods", "ActiveRecord::FinderMethods", "ActiveRecord::Associations::CollectionProxy", "ActiveRecord::Querying"],
                 given.map { _1.fetch(:answered_by) }
  end

  def test_it_writes_nothing_on_the_sheets
    text, report = written("record_finders", text: "class ::Parcel\nend\n", sources: {}, seen: {})
    assert_equal "class ::Parcel\nend\n", text
    refute report.key?(:unresolved)
  end
end

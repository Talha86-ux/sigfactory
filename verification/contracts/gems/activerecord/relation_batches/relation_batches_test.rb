# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models, and
# what it gives the gem: find_each and find_in_batches of the relation,
# the collection, and the model yield the model's records and return nil,
# in_batches on the relation and the model yields relations of the model,
# and nothing is put on a sheet when no conformance ran.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "relation_batches"
require_relative "../../../../queries/portable_model_sheet"
require_relative "../../../../readers/schema"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../pipeline/chain"

class RelationBatchesTest < Minitest::Test
  include Contracts::ContractCase

  FIND_EACH = "  def find_each: (?start: untyped, ?finish: untyped, ?batch_size: untyped, ?error_on_ignore: untyped, ?cursor: untyped, ?order: untyped) " \
              "{ (::Parcel) -> void } -> nil\n" \
              "               | (?start: untyped, ?finish: untyped, ?batch_size: untyped, ?error_on_ignore: untyped, ?cursor: untyped, ?order: untyped) " \
              "-> ::Enumerator[::Parcel, nil]\n"

  def sheet(name, collection:)
    klass = Schema.parse("class #{name}\nend").first
    PortableModelSheet.new(name, { columns: [], blocked: [], associations: [] }, klass).tap { _1.found(collection:) }
  end

  def test_the_relation_the_collection_and_the_model_yield_the_records
    parcel = sheet("Parcel", collection: true)
    text, report = written("relation_batches", models: [parcel], sources: {}, seen: {}, text: "class ::Parcel\nend\n")
    assert_equal "class ::Parcel\nend\n", text
    assert parcel.members(:relation).start_with?(FIND_EACH), parcel.members(:relation)
    assert_includes parcel.members(:relation), "{ (::Array[::Parcel]) -> void } -> nil\n"
    assert_equal parcel.members(:relation), parcel.members(:collection)
    assert parcel.members(:model).start_with?(FIND_EACH.sub("def find_each", "def self.find_each")), parcel.members(:model)
    assert_equal [{ name: "Parcel", collection: true }], report.fetch(:models)
  end

  def test_nothing_stands_on_a_sheet_when_no_conformance_ran
    parcel = sheet("Parcel", collection: true)
    _, report = written("relation_batches", models: [parcel], sources: {})
    assert_equal "no conformance ran", report.fetch(:unresolved)
    assert_equal "", parcel.members(:relation)
    assert_equal 0, parcel.entries
  end

  # The gem gets the types of the classes Active Record makes for each
  # model, filled with every model, and of the model's own object.
  def test_the_gem_gets_the_types_for_each_model
    given = Contracts::RelationBatches.gives
    assert_equal %w[%{model}::ActiveRecord_Relation#find_each %{model}::ActiveRecord_Associations_CollectionProxy#find_each %{model}::<<self#find_each
                    %{model}::ActiveRecord_Relation#find_in_batches %{model}::ActiveRecord_Associations_CollectionProxy#find_in_batches
                    %{model}::<<self#find_in_batches %{model}::ActiveRecord_Relation#in_batches
                    %{model}::ActiveRecord_Associations_CollectionProxy#in_batches %{model}::<<self#in_batches], given.map { _1.fetch(:method) }
    assert(given.all? { _1.fetch(:expands) == "models" })
    assert_equal %w[ActiveRecord::Batches ActiveRecord::Batches ActiveRecord::Querying] * 3, given.map { _1.fetch(:answered_by) }
    # Each batch of a relation's in_batches is a relation of the model's
    # relation class; a collection's are of its association relation,
    # which takes untyped, and the model's may be either, since `all`
    # under an association's scoping is the association relation.
    either = "(::%{model}::ActiveRecord_Relation | ::%{model}::ActiveRecord_AssociationRelation)"
    assert_equal ["{ (::%{model}::ActiveRecord_Relation) -> void } -> nil", "{ (untyped) -> void } -> nil", "{ (#{either}) -> void } -> nil"],
                 given.last(3).map { _1.fetch(:type)[/\{.*?-> nil/] }
    assert_equal FIND_EACH.sub("  def find_each: ", "").gsub(/\n +\| /, " | ").chomp.gsub("::Parcel", "::%{model}"), given.first.fetch(:type)
  end

  def test_the_checker_takes_the_records_and_refuses_an_integer
    members = %w[find_each find_in_batches].map { "  def #{_1}: #{Contracts::RelationBatches.type(_1, '::Parcel')}\n" }.join

    signatures = "class ::Parcel\nend\ninterface ::Parcel::_Query\n#{members}end\ninterface ::Parcel::_Rows\n#{members}end\n"
    report = { written: true, models: [{ name: "Parcel", collection: true }] }
    assert_equal 1, Contracts::RelationBatches.probe(signatures, report)
  end
end

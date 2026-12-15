# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models: each of
# the relation and of the collection yields the model's records, and
# nothing is put on a sheet when no conformance ran.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "relation_iteration"
require_relative "../../../../queries/portable_model_sheet"
require_relative "../../../../models/portable_schema"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class RelationIterationTest < Minitest::Test
  include Contracts::ContractCase

  def sheet(name, collection:)
    klass = PortableSchema.parse("class #{name}\nend").first
    PortableModelSheet.new(name, { columns: [], blocked: [], associations: [] }, klass).tap { _1.found(collection:) }
  end

  def test_each_of_the_relation_and_the_collection_yields_the_records
    parcel = sheet("Parcel", collection: true)
    stamp = sheet("Stamp", collection: false)
    text, report = written("relation_iteration", models: [parcel, stamp], sources: {}, seen: {}, text: "class ::Parcel\nend\n")
    assert_equal "class ::Parcel\nend\n", text
    each = "  def each: () { (::Parcel) -> void } -> ::Array[::Parcel]\n" \
      "          | () -> ::Enumerator[::Parcel, ::Array[::Parcel]]\n"
    assert_equal each, parcel.members(:relation)
    assert_equal each, parcel.members(:collection)
    assert_includes stamp.members(:relation), "() { (::Stamp) -> void } -> ::Array[::Stamp]"
    assert report.fetch(:written)
    assert_equal [{ name: "Parcel", collection: true }, { name: "Stamp", collection: false }], report.fetch(:models)
  end

  def test_nothing_stands_on_a_sheet_when_no_conformance_ran
    parcel = sheet("Parcel", collection: true)
    _, report = written("relation_iteration", models: [parcel], sources: {})
    assert_equal "no conformance ran", report.fetch(:unresolved)
    assert_equal "", parcel.members(:relation)
    assert_equal 0, parcel.entries
  end

  def test_the_checker_takes_the_records_and_refuses_an_integer
    signatures = <<~RBS
      class ::Parcel
      end
      module ::Parcel::_Query
        def each: () { (::Parcel) -> void } -> ::Array[::Parcel]
                | () -> ::Enumerator[::Parcel, ::Array[::Parcel]]
      end
      module ::Parcel::_Rows
        def each: () { (::Parcel) -> void } -> ::Array[::Parcel]
                | () -> ::Enumerator[::Parcel, ::Array[::Parcel]]
      end
    RBS
    signatures = signatures.sub("module ::Parcel::_Query", "interface ::Parcel::_Query").sub("module ::Parcel::_Rows", "interface ::Parcel::_Rows")
    report = { written: true, models: [{ name: "Parcel", collection: true }] }
    assert_equal 1, Contracts::RelationIteration.probe(signatures, report)
  end
end

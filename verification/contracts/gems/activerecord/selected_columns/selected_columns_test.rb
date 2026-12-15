# frozen_string_literal: true

# What the contract puts on the sheet of a made-up parcel model: select
# and reselect with its columns on the class and a relation, select on a
# collection, each with an untyped arm for the other forms; none on the
# class when the model defines select itself; nothing when no
# conformance ran or it did not see every form; and the signatures,
# with flow's reject, take the select of a collection once.

require "minitest/autorun"
require "rbs"
require_relative "../../../contract_case"
require_relative "selected_columns"
require_relative "../../../../queries/portable_model_sheet"

class SelectedColumnsTest < Minitest::Test
  include Contracts::ContractCase

  FORMS = %w[class relation collection block].freeze

  def sheet(body = "")
    klass = PortableSchema.parse("class Parcel\n#{body}end").first
    columns = [{ name: "id" }, { name: "label" }, { name: "weight in grams" }]
    PortableModelSheet.new("Parcel", { columns:, blocked: [], associations: [] }, klass).tap { _1.found(collection: true) }
  end

  def written_on(parcel, forms: FORMS) = written("selected_columns", models: [parcel], sources: {}, seen: { forms: })

  def test_the_columns_give_the_relation_and_a_block_an_array
    parcel = sheet
    text, report = written_on(parcel)
    assert_equal "", text
    assert_equal <<~RBS.gsub(/^/, "  "), parcel.members(:relation)
      def select: ((:id | :label), *(:id | :label)) -> ::Parcel::_Query
        | () { (::Parcel) -> boolish } -> ::Array[::Parcel]
        | (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
      def reselect: ((:id | :label), *(:id | :label)) -> ::Parcel::_Query
        | (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
    RBS
    assert_equal parcel.members(:relation).gsub(/^  def /, "  def self."), parcel.members(:model)
    assert_equal parcel.members(:relation).sub(/  def reselect: .*\z/m, ""), parcel.members(:collection)
    assert_equal [{ name: "Parcel", columns: %w[id label], class: true, collection: true }], report.fetch(:models)
  end

  def test_a_model_that_defines_select_keeps_its_own_on_the_class
    parcel = sheet("  def self.select(*) = super\n")
    _, report = written_on(parcel)
    assert_equal "", parcel.members(:model)
    assert_includes parcel.members(:relation), "def select: "
    refute report.fetch(:models).first.fetch(:class)
  end

  def test_a_model_with_no_collection_gets_no_select_on_one
    parcel = sheet.tap { _1.found(collection: false) }
    _, report = written_on(parcel)
    assert_equal "", parcel.members(:collection)
    refute report.fetch(:models).first.fetch(:collection)
  end

  def test_nothing_stands_when_no_conformance_ran_or_a_form_did_not_hold
    parcel = sheet
    _, report = written("selected_columns", models: [parcel], sources: {})
    assert_equal "no conformance ran", report.fetch(:unresolved)
    written_on(parcel, forms: FORMS - %w[block])
    assert_equal 0, parcel.entries
  end

  def test_the_members_parse_as_signatures
    parcel = sheet
    written_on(parcel)
    text = "class ::Parcel\n#{parcel.members(:model)}end\ninterface ::Parcel::_Query\n#{parcel.members(:relation)}end\n"
    RBS::Parser.parse_signature(text)
  end
end

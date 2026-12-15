# frozen_string_literal: true

# What the contract puts on the sheets of made-up models: every sheet
# names the subquery type for its where keys, the relations of a model
# with the implicit id get the marker, and a model with another primary
# key does not; the interface is written once; nothing stands when no
# conformance ran or a part of it did not hold.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "subqueries"
require_relative "../../../../queries/portable_model_sheet"

class SubqueriesTest < Minitest::Test
  include Contracts::ContractCase

  HELD = %w[column association primary_key].freeze

  def sheet(name, columns, body = "")
    klass = PortableSchema.parse("class #{name}\n#{body}end").first
    PortableModelSheet.new(name, { columns:, blocked: [], associations: [] }, klass)
  end

  def models
    [sheet("Parcel", [{ name: "id", implicit: true }, { name: "label" }]),
      sheet("Tally", [{ name: "shelf" }]),
      sheet("Ledger", [{ name: "id", implicit: true }], "  self.primary_key = \"code\"\n")]
  end

  def written_on(sheets, held: HELD) = written("subqueries", models: sheets, sources: {}, seen: { held: })

  def test_every_sheet_names_the_type_and_a_keyed_relation_meets_it
    parcel, tally, ledger = sheets = models
    text, report = written_on(sheets)
    assert_equal "interface ::ActiveRecord::_Subquery\n  def arel: (?untyped) -> untyped\nend\n", text
    assert_equal ["::ActiveRecord::_Subquery"] * 3, sheets.map { _1.facts[:where_relation] }
    %i[relation collection left].each { assert_equal "  def arel: (?untyped) -> untyped\n", parcel.members(_1) }
    [tally, ledger].each { |other| %i[relation collection left].each { assert_equal "", other.members(_1) } }
    assert_equal [{ name: "Parcel", subquery: true }, { name: "Tally", subquery: false }, { name: "Ledger", subquery: false }], report.fetch(:models)
  end

  def test_nothing_stands_when_no_conformance_ran_or_a_part_did_not_hold
    sheets = models
    _, report = written("subqueries", models: sheets, sources: {})
    assert_equal "no conformance ran", report.fetch(:unresolved)
    text, = written_on(sheets, held: HELD - %w[association])
    assert_equal "", text
    assert(sheets.all? { _1.facts[:where_relation].nil? && _1.entries.zero? })
  end
end

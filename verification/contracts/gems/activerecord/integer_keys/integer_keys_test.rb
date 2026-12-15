# frozen_string_literal: true

# What the contract puts on the sheets of made-up models: a model with
# the implicit integer id says its key takes a String; a model with
# another primary key, with no id, or whose id another contract typed
# does not; nothing stands when no conformance ran or a part of it did
# not hold.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "integer_keys"
require_relative "../../../../queries/portable_model_sheet"

class IntegerKeysTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::IntegerKeys::SEEN

  def sheet(name, columns, body = "", id: "::Integer?")
    klass = Schema.parse("class #{name}\n#{body}end").first
    sheet = PortableModelSheet.new(name, { columns:, blocked: [], associations: [], table: name.downcase }, klass)
    sheet.key("id", where: id) if columns.any? { _1[:name] == "id" }
    sheet
  end

  def models
    [sheet("Parcel", [{ name: "id", implicit: true }, { name: "label" }]),
      sheet("Tally", [{ name: "shelf" }]),
      sheet("Ledger", [{ name: "id", implicit: true }], "  self.primary_key = \"code\"\n"),
      sheet("Stamp", [{ name: "id", implicit: true }], id: "(::Stamp::Id | ::Integer | ::String)?")]
  end

  def written_on(sheets, seen: SEEN) = written("integer_keys", models: sheets, sources: {}, seen:)

  def test_only_the_implicit_integer_id_takes_a_string
    parcel, *others = sheets = models
    text, report = written_on(sheets)
    assert_equal "", text
    assert_equal "::String", parcel.facts[:key_strings]
    others.each { assert_nil _1.facts[:key_strings], _1.name }
    assert_equal [{ name: "Parcel", strings: true }, { name: "Tally", strings: false }, { name: "Ledger", strings: false }, { name: "Stamp", strings: false }],
                 report.fetch(:models)
  end

  def test_nothing_stands_when_no_conformance_ran_or_a_part_did_not_hold
    sheets = models
    _, report = written("integer_keys", models: sheets, sources: {})
    assert_equal "no conformance ran", report.fetch(:unresolved)
    assert_raises(RuntimeError) { written_on(models, seen: SEEN.merge(out_of_range: false)) }
    assert(sheets.all? { _1.facts[:key_strings].nil? })
  end

end

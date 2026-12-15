# frozen_string_literal: true

# Lean holds the classes and the numbers that the conformance saw to the
# codec's model: an identifier of another table is refused, one of its
# own is written as its number, and a loaded list keeps the nil. The
# certificate fails when the conformance saw one table's class twice,
# and the writer stops when a reader is not the identifier it noted.

require "minitest/autorun"
require_relative "../../../contract_case"

class TypedIdsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def report(id: "Parcel::Id", foreign: "Bin::Id", fields: [["Parcel", "bin_id", "Bin::Id"]])
    shown = ->(name, value) { { "class" => name, "value" => value } }
    { "classes" => fields.map(&:last).uniq,
      "fields" => fields.map { |owner, field, nominal| { "owner" => owner, "field" => field, "nominal" => nominal, "read" => "::#{nominal}?" } },
      "readers" => [{ "owner" => "Bin", "method" => "parcel_ids", "nominal" => "Parcel::Id" }],
      "observations" => { "id" => [shown.(id, 7)], "foreign" => [shown.(foreign, 3)], "found" => [shown.(foreign, 3)],
        "selected" => [shown.(id, 7)], "unsaved" => [shown.(id, 7), nil], "rejected" => [true, true], "invalid_nil" => true } }
  end

  def signatures(fields = [["Parcel", "bin_id", "Bin::Id"]])
    text = +"class ::Bin\n  def parcel_ids: () -> ::Array[::Parcel::Id?]\nend\n"
    fields.map(&:last).uniq.each { text << "class ::#{_1} < ::TypedId[::Integer]\n  def self.[]: (::Integer) -> instance\nend\n" }
    fields.each { |owner, field, nominal| text << "class ::#{owner}\n  def #{field}: () -> ::#{nominal}?\nend\n" }
    text
  end

  def test_lean_holds_the_codec_to_what_the_conformance_saw
    held, printed = certified("typed_ids", report: report, signatures: signatures)
    assert held, printed
  end

  def test_many_typed_columns_certify
    fields = (1..MANY).map { ["Parcel", "bin_#{_1}_id", "Bin#{_1}::Id"] }
    held, printed = certified("typed_ids", report: report(fields:), signatures: signatures(fields))
    assert held, printed
  end

  def test_one_class_seen_twice_is_not_refused
    held, = certified("typed_ids", report: report(id: "Bin::Id"), signatures: signatures)
    refute held
  end

  def test_a_reader_that_is_no_identifier_stops_the_writer
    assert_raises(RuntimeError) { certified("typed_ids", report: report, signatures: signatures.sub("-> ::Bin::Id?", "-> ::Integer?")) }
  end
end

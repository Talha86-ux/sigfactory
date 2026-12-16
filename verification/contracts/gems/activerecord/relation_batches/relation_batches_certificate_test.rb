# frozen_string_literal: true

# Holds the certificate of the batches contract to what it is for: Lean
# accepts signatures whose find_each and find_in_batches on a model's
# relation and collection yield the model's records, one by one or as
# arrays, and return nil, and refuses one that yields another type,
# returns another type, takes other options, or leaves an overload out.
# Each case runs `certify` and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "relation_batches"

class RelationBatchesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def members(model) = %w[find_each find_in_batches].map { "  def #{_1}: #{Contracts::RelationBatches.type(_1, "::#{model}")}\n" }.join

  def signatures(model = "Parcel") = "class ::#{model}\nend\ninterface ::#{model}::_Query\n#{members(model)}end\ninterface ::#{model}::_Rows\n#{members(model)}end\n"

  def accepted(written, collection: true)
    certified("relation_batches", report: { models: [{ name: "Parcel", collection: }] }, signatures: written)
  end

  def test_the_overloads_of_the_batches_are_accepted_and_each_change_is_refused
    written = signatures
    assert_certificate(
      refused: /batches .*is false/m,
      "another record" => [written.sub("{ (::Parcel) -> void }", "{ (::Integer) -> void }")],
      "a record for an array" => [written.sub("{ (::Array[::Parcel]) -> void }", "{ (::Parcel) -> void }")],
      "another result" => [written.sub("{ (::Parcel) -> void } -> nil", "{ (::Parcel) -> void } -> ::Parcel")],
      "another enumerator" => [written.sub("::Enumerator[::Parcel, nil]", "::Enumerator[::Parcel, untyped]")],
      "another option" => [written.sub("?batch_size: untyped", "?batch_size: ::Integer")],
      "an overload left out" => [written.sub(/ \| \([^\n]*-> ::Enumerator\[::Parcel, nil\]/, "")],
      "the collection left out" => [written.sub("interface ::Parcel::_Rows\n#{members('Parcel')}end\n", "interface ::Parcel::_Rows\nend\n")]
    ) { |signatures = written| accepted(signatures) }
  end

  def test_the_collection_is_left_out_where_the_report_says
    assert_equal [true, ""], accepted(signatures.sub("interface ::Parcel::_Rows\n#{members('Parcel')}end\n", ""), collection: false)
  end

  MODELS = (1..MANY).map { "Parcel#{_1}" }.freeze

  # Lean decides the statement over many models, and a long record
  # among them, which the decoding keeps as text, is refused by Lean and
  # not by the text that holds it.

  def test_many_models_are_accepted_and_a_long_record_among_them_is_refused
    all = MODELS.map { signatures(_1) }.join
    many = ->(written) { certified("relation_batches", report: { models: MODELS.map { { name: _1, collection: true } } }, signatures: written) }
    assert_certificate(
      refused: /batches .*is false/m,
      "a long record among many models" => [all.sub("{ (::Parcel60) -> void }", "{ (#{LONG_TYPE}) -> void }")]
    ) { |written = all| many.(written) }
  end
end

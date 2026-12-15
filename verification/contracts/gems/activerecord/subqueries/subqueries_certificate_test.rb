# frozen_string_literal: true

# Holds the certificate of the subquery contract to what it is for: Lean
# accepts a model whose every where key takes the subquery type and whose
# relation declares the marker, and refuses a key without the arm and a
# keyed relation without the marker. The long case gives a model of many
# keys with long types, as a target writes them. Each case runs
# `certify` and Lean on a made-up output folder, so it needs `lean` and
# no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "subqueries"

class SubqueriesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  ARM = "::ActiveRecord::_Subquery"
  TIME = "::Time | ::ActiveSupport::TimeWithZone | ::String | nil | ::Array[::Time | ::ActiveSupport::TimeWithZone | ::String | nil] | ::Range[(::Time | ::ActiveSupport::TimeWithZone | nil)]"
  INTEGER = "::Integer? | ::Array[::Integer?] | ::Set[::Integer?] | ::Range[(::Integer | nil)] | ::ActiveRecord::Base"

  def signatures(keys, marker: true)
    fields = keys.map { |key, type| "?#{key}: #{type} | #{ARM}" }.join(", ")
    "interface ::ActiveRecord::_Subquery\n  def arel: (?untyped) -> untyped\nend\n" \
      "class ::Parcel\n  type query_attributes = { #{fields} }\nend\n" \
      "interface ::Parcel::_Query\n#{marker ? "  def arel: (?untyped) -> untyped\n" : ''}end\n"
  end

  def accepted(text, subquery: true) =
    certified("subqueries", report: { models: [{ name: "Parcel", subquery: }] }, signatures: text)

  def test_a_model_whose_keys_take_a_relation_is_accepted
    assert_equal [true, ""], accepted(signatures({ "id" => INTEGER, "label" => "::String?" }))
  end

  def test_a_long_model_is_accepted
    keys = (1..40).to_h { |i| ["column_number_#{i}", i.even? ? TIME : INTEGER] }
    assert_equal [true, ""], accepted(signatures(keys))
  end

  def test_a_relation_without_the_marker_is_refused
    assert_certificate(
      "a relation without the marker" => [signatures({ "id" => INTEGER }, marker: false)]
    ) { |text = signatures({ "id" => INTEGER, "label" => "::String?" })| accepted(text) }
    assert accepted(signatures({ "id" => INTEGER }, marker: false), subquery: false).first
  end

  # The old test held this change to the certified statement, so its
  # refusal names that statement.
  def test_a_key_without_the_arm_is_refused_by_the_certified_statement
    text = signatures({ "id" => INTEGER, "label" => "::String?" })
    assert_certificate(
      refused: /certified .*is false/m,
      "a key without the arm" => [text.sub("?label: ::String? | #{ARM}", "?label: ::String?")]
    ) { |changed = text| accepted(changed) }
  end
end

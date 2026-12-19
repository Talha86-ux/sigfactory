# frozen_string_literal: true

# Lean holds what the conformance saw of String ids to the model of the
# key's serialize. Each change below takes one answer away, and Lean
# refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "integer_keys"

class IntegerKeysCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::IntegerKeys
  SEEN = CONTRACT::SEEN.transform_keys(&:to_s)

  def certify(**changed)
    certified("integer_keys", report: { "observations" => SEEN.merge(changed.transform_keys(&:to_s)) }, signatures: "")
  end

  def test_lean_holds_the_finds_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a model's find that missed the record of a numeric String" => { model: false },
      "a loaded collection that missed it" => { loaded: false },
      "a String that is not a number that found a row" => { missing: false },
      "a String out of range that found a row" => { out_of_range: false }
    ) { |**changed| certify(**changed) }
  end

  def test_a_way_the_conformance_did_not_take_stops_the_certificate
    assert_raises(KeyError) do
      certified("integer_keys", report: { "observations" => SEEN.except("where") }, signatures: "")
    end
  end
end

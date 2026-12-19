# frozen_string_literal: true

# Lean holds what the conformance saw to the model of a helper method:
# each kind of call through the view gives the very object the
# controller's method gives. Each change below takes one away, and Lean
# refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "helper_methods"

class HelperMethodsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def report(**changed)
    { "observations" => { "same" => Contracts::HelperMethods::SAME.merge(changed.transform_keys(&:to_s)) } }
  end

  def test_lean_holds_each_call_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a helper that gives a copy" => { "no argument": false },
      "a helper that reaches the overridden method" => { "an override in a subclass": false }
    ) { |**changed| certified("helper_methods", report: report(**changed), signatures: "") }
  end

  def test_a_row_the_conformance_did_not_hand_over_stops_the_writer
    same = Contracts::HelperMethods::SAME.except("a block")
    assert_raises(KeyError) { certified("helper_methods", report: { "observations" => { "same" => same } }, signatures: "") }
  end
end

# frozen_string_literal: true

# Lean holds what the conformance saw for each kind of delegate.
# Each change below takes one kind away or makes it give something else,
# and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "delegations"

class DelegationsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SAME = Contracts::Delegations::SAME

  def certify(same: SAME)
    certified("delegations", report: { "observations" => { "same" => same } }, signatures: "")
  end

  def test_lean_holds_each_kind_and_each_change_is_refused
    assert_certificate(
      "an allow_nil that gave something else" => { same: SAME.merge("allow_nil with a nil target gives nil" => false) },
      "a target called twice" => { same: SAME.merge("the target is called once" => false) },
      "no delegate to an instance variable seen" => { same: SAME.except("to an instance variable") },
      "a kind the model does not hold" => { same: SAME.merge("a delegate of its own" => true) }
    ) { |**changed| certify(**changed) }
  end
end

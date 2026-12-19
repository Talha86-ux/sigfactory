# frozen_string_literal: true

# Lean holds the cases Turbo's helper gave, with the cable assertions'
# model. Each change below takes a case away or makes one count wrong,
# and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "turbo_test_helper"

class TurboTestHelperCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CASES = Contracts::CableAssertions::CASES

  def certify(cases: CASES)
    certified("turbo_test_helper", report: { "observations" => { "cases" => cases } }, signatures: "")
  end

  def test_lean_holds_each_case_and_each_change_is_refused
    assert_certificate(
      "a case not run" => { cases: CASES.except("delta") },
      "a count that passed on prior messages" => { cases: CASES.merge("delta" => CASES.fetch("delta").merge("expected" => 3)) },
      "a payload that passed with no match" => { cases: CASES.merge("payload" => { "matching" => 0, "gave" => "passed" }) }
    ) { |**changed| certify(**changed) }
  end
end

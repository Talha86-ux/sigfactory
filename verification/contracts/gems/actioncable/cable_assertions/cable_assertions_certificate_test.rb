# frozen_string_literal: true

# Holds the certificate of the cable assertion contract to what it is
# for: Lean accepts the cases the conformance saw beside the signatures
# the contract writes, and refuses a changed case, a changed return, and
# a block written as required. Each case runs `certify` and Lean on a
# made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "cable_assertions"

class CableAssertionsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    module ::ActionCable
    end
    module ::ActionCable::TestHelper
      def assert_broadcasts: (::String, ::Integer) ?{ () -> void } -> true
      def assert_no_broadcasts: (::String) ?{ () -> void } -> true
      def assert_broadcast_on: (::String, top) ?{ () -> void } -> true
    end
  RBS
  CASES = Contracts::CableAssertions::CASES

  def accepted(cases: CASES, signatures: SIGNATURES)
    certified("cable_assertions", report: { observations: { cases: } }, signatures:)
  end

  def test_what_the_cases_gave_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a count that passed with other messages" => { cases: CASES.merge("delta" => CASES.fetch("delta").merge("before" => 0)) },
      "a payload that passed with no message" => { cases: CASES.merge("payload" => { "matching" => 0, "gave" => "passed" }) },
      "a changed return" => { signatures: SIGNATURES.sub("(::String, top) ?{ () -> void } -> true", "(::String, top) ?{ () -> void } -> bool") },
      "a required block" => { signatures: SIGNATURES.sub("(::String) ?{ () -> void } -> true", "(::String) { () -> void } -> true") }
    ) { |**change| accepted(**change) }
  end
end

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

  def test_what_the_cases_gave_is_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_count_that_passed_with_other_messages_is_refused
    taken, printed = accepted(cases: CASES.merge("delta" => CASES.fetch("delta").merge("before" => 0)))
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_payload_that_passed_with_no_message_is_refused
    refute accepted(cases: CASES.merge("payload" => { "matching" => 0, "gave" => "passed" })).first
  end

  def test_a_changed_return_is_refused
    refute accepted(signatures: SIGNATURES.sub("(::String, top) ?{ () -> void } -> true", "(::String, top) ?{ () -> void } -> bool")).first
  end

  def test_a_required_block_is_refused
    refute accepted(signatures: SIGNATURES.sub("(::String) ?{ () -> void } -> true", "(::String) { () -> void } -> true")).first
  end
end

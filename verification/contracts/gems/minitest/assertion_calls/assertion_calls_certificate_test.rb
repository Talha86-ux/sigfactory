# frozen_string_literal: true

# Holds the certificate of the assertion contract to what it is for: Lean
# accepts the outcomes that the conformance saw beside the signatures the
# contract writes, and refuses an assert_match written to give true, and a
# failure that did not raise. Each case runs `certify` and Lean on a
# made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "assertion_calls"

class AssertionCallsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    module ::Minitest::Assertions
      interface _AssertionIncludes[A]
        def include?: (A) -> boolish
      end

      def assert_match: ((::Regexp | ::String), ::String?, ?::String?) -> ::MatchData
      def assert_empty: (top, ?::String?) -> true
      def assert_includes: [A] (_AssertionIncludes[A], A, ?::String?) -> true
    end
    class ::ActiveSupport::TestCase
      def assert_no_match: ((::Regexp | ::String), ::String?, ?::String?) -> true
    end
  RBS
  PASSED = Contracts::AssertionCalls::RESULTS
  FAILED = PASSED.keys.to_h { [_1, "raised"] }

  def accepted(signatures: SIGNATURES, failed: FAILED)
    certified("assertion_calls", report: { passed: PASSED, failed: }, signatures: "module ::Minitest\nend\nclass ::ActiveSupport\nend\n#{signatures}")
  end

  def test_what_the_assertions_gave_is_accepted
    assert_equal [true, ""], accepted
  end

  def test_an_assert_match_written_to_give_true_is_refused
    taken, printed = accepted(signatures: SIGNATURES.sub("-> ::MatchData", "-> true"))
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_failure_that_did_not_raise_is_refused
    refute accepted(failed: FAILED.merge("assert_empty" => "passed")).first
  end
end

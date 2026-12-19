# frozen_string_literal: true

# Lean holds what the conformance saw for each kind of memoized helper.
# Each change below takes one kind away, or makes it give another
# object, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "memoized_helpers"

class MemoizedHelpersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SAME = Contracts::MemoizedHelpers::SAME

  def certify(same: SAME)
    certified("memoized_helpers", report: { "observations" => { "same" => same } }, signatures: "")
  end

  def test_lean_holds_each_kind_and_each_change_is_refused
    assert_certificate(
      "a let that ran its block again" => { same: SAME.merge("let, called again" => false) },
      "a subject not seen" => { same: SAME.except("subject!") },
      "a kind the contract does not name" => { same: SAME.merge("its" => true) }
    ) { |**changed| certify(**changed) }
  end
end

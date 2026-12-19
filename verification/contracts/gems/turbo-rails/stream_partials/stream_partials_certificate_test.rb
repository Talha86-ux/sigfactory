# frozen_string_literal: true

# Lean holds what the conformance saw for each action. Each change below
# takes one action away, or makes it render in another view, and Lean
# refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "stream_partials"

class StreamPartialsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SAME = Contracts::StreamPartials::SAME

  def certify(same: SAME)
    certified("stream_partials", report: { "observations" => { "same" => same } }, signatures: "")
  end

  def test_lean_holds_each_action_and_each_change_is_refused
    assert_certificate(
      "an action in another view" => { same: SAME.merge("append" => false) },
      "an action not seen" => { same: SAME.except("after_all") },
      "an action the contract does not name" => { same: SAME.merge("remove" => true) }
    ) { |**changed| certify(**changed) }
  end
end

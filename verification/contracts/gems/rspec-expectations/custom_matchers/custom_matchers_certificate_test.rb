# frozen_string_literal: true

# Lean holds what the conformance saw to its model of the matcher DSL.
# Each change below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "custom_matchers"

class CustomMatchersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = { "positive" => true, "negative" => true, "receivers" => true }.freeze

  def certify(**changes)
    certified("custom_matchers", report: { "observations" => SEEN.merge(changes.transform_keys(&:to_s)) }, signatures: "")
  end

  def test_lean_holds_the_matchers_and_each_change_is_refused
    assert_certificate(
      "a matcher that did not match" => { positive: false },
      "a negated matcher that matched its base" => { negative: false },
      "a block on another receiver" => { receivers: nil }
    ) { |**changed| certify(**changed) }
  end
end

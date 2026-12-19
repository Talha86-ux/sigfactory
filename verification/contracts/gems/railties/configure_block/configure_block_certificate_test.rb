# frozen_string_literal: true

# Lean holds what the conformance saw to its model of instance_eval.
# Each change below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "configure_block"

class ConfigureBlockCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = { "receiver" => true, "argument" => true, "once" => true }.freeze

  def certify(**changes)
    certified("configure_block", report: { "observations" => SEEN.merge(changes.transform_keys(&:to_s)) }, signatures: "")
  end

  def test_lean_holds_the_block_and_each_change_is_refused
    assert_certificate(
      "a block on another receiver" => { receiver: false },
      "no argument" => { argument: nil },
      "a block run twice" => { once: false }
    ) { |**changed| certify(**changed) }
  end
end

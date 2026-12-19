# frozen_string_literal: true

# Lean holds what the conformance saw for each parser to its model of
# instance_eval and the kept entity. Each change below takes one answer
# away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "rule_blocks"

class RuleBlocksCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::RuleBlocks::SEEN

  def certify(seen: SEEN)
    certified("rule_blocks", report: { "observations" => seen }, signatures: "")
  end

  def test_lean_holds_each_parser_and_each_change_is_refused
    assert_certificate(
      "a block on another parser" => { seen: SEEN.merge("self" => SEEN.fetch("self").merge("another" => false)) },
      "no argument for the subclass" => { seen: SEEN.merge("argument" => SEEN.fetch("argument").merge("subclass" => false)) },
      "a block run twice" => { seen: SEEN.merge("once" => SEEN.fetch("once").merge("parser" => false)) },
      "no subclass seen" => { seen: SEEN.transform_values { _1.except("subclass") } }
    ) { |**changed| certify(**changed) }
  end
end

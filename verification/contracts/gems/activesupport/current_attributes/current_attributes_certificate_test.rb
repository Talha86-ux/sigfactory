# frozen_string_literal: true

# Lean holds what the conformance saw for each kind of class method.
# Each change below takes one kind away or makes it give something else,
# and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "current_attributes"

class CurrentAttributesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SAME = Contracts::CurrentAttributes::SAME

  def certify(same: SAME)
    certified("current_attributes", report: { "observations" => { "same" => same } }, signatures: "")
  end

  def test_lean_holds_each_kind_and_each_change_is_refused
    assert_certificate(
      "a def that gave something else" => { same: SAME.merge("a def" => false) },
      "one instance per call" => { same: SAME.merge("one instance for the class" => false) },
      "no subclass seen" => { same: SAME.except("a subclass has its own instance") },
      "a kind the model does not hold" => { same: SAME.merge("a class method of its own" => true) }
    ) { |**changed| certify(**changed) }
  end
end

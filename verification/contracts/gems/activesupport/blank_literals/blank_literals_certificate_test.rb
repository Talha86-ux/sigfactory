# frozen_string_literal: true

# Lean holds what blank? and present? gave on nil, false, and true, and
# the written returns, to the six literal bodies. Each change below takes
# one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "blank_literals"

class BlankLiteralsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = "class NilClass\n  def blank?: () -> true\n  def present?: () -> false\nend\n" \
               "class FalseClass\n  def blank?: () -> true\n  def present?: () -> false\nend\n" \
               "class TrueClass\n  def blank?: () -> false\n  def present?: () -> true\nend\n"
  GAVE = Contracts::BlankLiterals::GAVE

  def certify(gave: GAVE, signatures: SIGNATURES)
    certified("blank_literals", report: { "observations" => { "gave" => gave } }, signatures:)
  end

  def test_lean_holds_the_calls_and_the_returns_and_each_change_is_refused
    assert_certificate(
      "a present nil" => { gave: GAVE.merge("NilClass" => [false, true]) },
      "a blank true" => { gave: GAVE.merge("TrueClass" => [true, true]) },
      "an owner missing" => { gave: GAVE.except("FalseClass") },
      "a written bool" => { signatures: SIGNATURES.sub("def present?: () -> false", "def present?: () -> bool") },
      "a return written twice" => { signatures: SIGNATURES + "class TrueClass\n  def blank?: () -> false\nend\n" }
    ) { |**changed| certify(**changed) }
  end
end

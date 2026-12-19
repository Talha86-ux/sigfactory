# frozen_string_literal: true

# Lean holds the self the conformance saw in each block, and what each
# first argument did, to its model of the marker lines. Each change below
# takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "definitions"

class DefinitionsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SELVES = Contracts::Definitions::SEEN.fetch("selves")
  ARGUMENTS = Contracts::Definitions::SEEN.fetch("arguments")

  def certify(selves: SELVES, arguments: ARGUMENTS)
    certified("definitions", report: { "observations" => { "selves" => selves, "arguments" => arguments } }, signatures: "")
  end

  def test_lean_holds_the_selves_and_the_arguments_and_each_change_is_refused
    assert_certificate(
      "an attribute block on the proxy" => { selves: SELVES.merge("attribute" => "FactoryBot::DefinitionProxy") },
      "a callback on a class the model does not hold" => { selves: SELVES.merge("after" => "Object") },
      "no transient block seen" => { selves: SELVES.except("transient") },
      "a string that declared an attribute" => { arguments: ARGUMENTS.merge("string" => "declared") },
      "a nil that raised" => { arguments: ARGUMENTS.merge("nil" => "NoMethodError") },
      "no hash without factory seen" => { arguments: ARGUMENTS.except("hash") }
    ) { |**changed| certify(**changed) }
  end
end

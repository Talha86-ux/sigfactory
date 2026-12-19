# frozen_string_literal: true

# Lean holds what each call of the conformance's fixture reader gave to
# the model of access_fixture. Each change below takes one answer away,
# and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "fixture_readers"

class FixtureReadersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::FixtureReaders
  ANSWERS = CONTRACT::SEEN.fetch("answers")

  def certify(changed = {})
    certified("fixture_readers", report: { "observations" => { "answers" => ANSWERS.merge(changed) } }, signatures: "")
  end

  def test_lean_holds_the_answers_to_the_model_and_each_change_is_refused
    assert_certificate(
      "one name that gave an Array" => { one: "Array:1" },
      "one name and :reload that gave an Array" => { reload: "Array:1" },
      "two names that gave one record" => { two: "SigfactoryCrate" },
      ":reload alone that gave one record" => { reload_alone: "SigfactoryCrate" },
      "no name that missed a fixture" => { none: "Array:1" }
    ) { |**changed| certify(changed.transform_keys(&:to_s)) }
  end

  def test_a_call_the_conformance_did_not_make_stops_the_certificate
    assert_raises(KeyError) do
      certified("fixture_readers", report: { "observations" => { "answers" => ANSWERS.except("two") } }, signatures: "")
    end
  end
end

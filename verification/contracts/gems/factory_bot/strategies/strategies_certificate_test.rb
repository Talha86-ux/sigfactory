# frozen_string_literal: true

# Lean holds what each call of the conformance gave to its model of the
# run and the kind the contract writes. Each change below gives a state
# the model does not allow, or takes a call away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "strategies"

class StrategiesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  RECORDS = Contracts::Strategies::SEEN.fetch("records")

  def certify(records: RECORDS)
    certified("strategies", report: { "observations" => { "records" => records } }, signatures: "")
  end

  def test_lean_holds_each_call_and_each_change_is_refused
    assert_certificate(
      "a create that did not save" => { records: RECORDS.merge("create" => "SigfactoryCrate new") },
      "a list with one record unsaved" => { records: RECORDS.merge("create_list" => "Array:2 saved,new") },
      "a build that gave another class" => { records: RECORDS.merge("build" => "String") },
      "a trait it cannot name that built a record" => { records: RECORDS.merge("unregistered_trait" => "SigfactoryCrate new") },
      "no build_stubbed seen" => { records: RECORDS.except("build_stubbed") }
    ) { |**changed| certify(**changed) }
  end
end

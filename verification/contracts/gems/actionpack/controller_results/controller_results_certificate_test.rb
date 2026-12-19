# frozen_string_literal: true

# Lean holds what the conformance saw to the model of controller
# results: each redirect gives the Integer status it set, each head
# gives true, and a redirect with no status gives 302. Each change below
# takes one of those away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "controller_results"

class ControllerResultsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def report(**changed)
    seen = Contracts::ControllerResults::SEEN.transform_values(&:dup).merge(changed.transform_keys(&:to_s))
    { "observations" => seen }
  end

  def test_lean_holds_the_results_to_what_the_conformance_saw_and_each_change_is_refused
    assert_certificate(
      "a redirect that gives the path" => { redirect_status: ["/parcels", 303] },
      "a redirect that gives the status as a String" => { redirect_code: ["301", 301] },
      "a redirect that gives another status than it set" => { back: [303, 302] },
      "a head that gives the status" => { head: [204, 204] },
      "a redirect with no status that gives another default" => { redirect: [303, 303] }
    ) { |**changed| certified("controller_results", report: report(**changed), signatures: "") }
  end

  def test_a_row_the_conformance_did_not_hand_over_stops_the_writer
    seen = report["observations"].except("back_fallback")
    assert_raises(KeyError) { certified("controller_results", report: { "observations" => seen }, signatures: "") }
  end
end

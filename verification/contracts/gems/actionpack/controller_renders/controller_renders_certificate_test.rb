# frozen_string_literal: true

# Lean holds what the conformance saw to the model of controller
# renders: each render gives a String that is the response's body. Each
# change below takes one of those away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "controller_renders"

class ControllerRendersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def report(**changed)
    seen = Contracts::ControllerRenders::SEEN.transform_values(&:dup).merge(changed.transform_keys(&:to_s))
    { "observations" => seen }
  end

  def test_lean_holds_the_renders_to_what_the_conformance_saw_and_each_change_is_refused
    assert_certificate(
      "a render that gives a streaming body" => { plain: ["ActionDispatch::Response::RackBody", true] },
      "a render that gives a Hash" => { json: ["Hash", true] },
      "a render that gives another value than its body" => { inline: ["ActiveSupport::SafeBuffer", false] }
    ) { |**changed| certified("controller_renders", report: report(**changed), signatures: "") }
  end

  def test_a_row_the_conformance_did_not_hand_over_stops_the_writer
    seen = report["observations"].except("nothing")
    assert_raises(KeyError) { certified("controller_renders", report: { "observations" => seen }, signatures: "") }
  end
end

# frozen_string_literal: true

# Lean holds what the conformance saw to its model of the kept proxy.
# Each change below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "any_instance"

class AnyInstanceCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = { "proxy" => "Mocha::ClassMethods::AnyInstance", "repeated" => true, "separate" => true }.freeze

  def certify(**changes)
    certified("any_instance", report: { "observations" => SEEN.merge(changes.transform_keys(&:to_s)) }, signatures: "")
  end

  def test_lean_holds_the_proxy_and_each_change_is_refused
    assert_certificate(
      "a proxy of another class" => { proxy: "Mocha::Mock" },
      "a new proxy on each call" => { repeated: false },
      "one proxy for two classes" => { separate: false }
    ) { |**changed| certify(**changed) }
  end
end

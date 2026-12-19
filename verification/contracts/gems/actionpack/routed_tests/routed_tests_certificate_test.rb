# frozen_string_literal: true

# Lean holds the path each kind of test gave for the conformance's named
# route to the path the model's route helper gives. Each change below
# takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "routed_tests"

class RoutedTestsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::RoutedTests

  def report(**changed)
    paths = CONTRACT::PATHS.merge(changed.transform_keys { CONTRACT.const_get(_1.to_s.upcase) })
    { "observations" => { "paths" => paths } }
  end

  def certify(**changed) = certified("routed_tests", report: report(**changed), signatures: "")

  def test_lean_holds_the_paths_to_the_model_and_each_change_is_refused
    assert_certificate(
      "an integration test that gave the route without its argument" => { integration: "/shelves" },
      "a runner that gave another route's path" => { runner: "/parcels/3" },
      "an argument put in twice" => { integration: "/shelves/33" }
    ) { |**changed| certify(**changed) }
  end

  def test_a_kind_of_test_the_conformance_did_not_run_stops_the_certificate
    assert_raises(KeyError) do
      certified("routed_tests", report: { "observations" => { "paths" => CONTRACT::PATHS.except(CONTRACT::RUNNER) } }, signatures: "")
    end
  end
end

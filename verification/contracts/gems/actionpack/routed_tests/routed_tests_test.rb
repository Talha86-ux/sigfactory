# frozen_string_literal: true

# What the routed tests contract does on a made-up run: it writes no
# signature, it names what the gem reads through, and it stops the run
# when the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "routed_tests"

class RoutedTestsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/action_dispatch/testing/integration.rb" => { gem: "actionpack-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::RoutedTests::SEEN.transform_keys(&:to_sym)

  def test_it_names_the_test_classes_and_writes_no_signature
    text, = written("routed_tests", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal [{ class: "ActionDispatch::IntegrationTest", by: Contracts::RoutedTests::INTEGRATION_BY },
                  { class: "ActionDispatch::Integration::Runner", by: Contracts::RoutedTests::INTEGRATION_BY },
                  { class: "ActionDispatch::SystemTestCase", by: Contracts::RoutedTests::SYSTEM_BY }],
                 Contracts::RoutedTests.routed_tests
  end

  # The gem gives the route helpers to tests of the very classes the
  # contract names.
  def test_the_classes_are_the_ones_the_gem_reads
    require_relative "../../../../../lib/sigfactory/signatures"
    assert_equal Sigfactory::Signatures::ROUTED_TESTS, Contracts::RoutedTests.routed_tests.map { _1.fetch(:class) }
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { paths: { "ActionDispatch::IntegrationTest" => "/shelves" } }
    assert_raises(RuntimeError) { written("routed_tests", text: BEFORE, sources: SOURCES, seen:) }
  end
end

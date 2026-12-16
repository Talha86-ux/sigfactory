# frozen_string_literal: true

# What the helper tests contract does on a made-up run: it writes no
# signature, it names what the gem reads through, and it stops the run
# when the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "helper_tests"

class HelperTestsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/action_view/test_case.rb" => { gem: "actionview-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::HelperTests::SEEN.transform_keys(&:to_sym)

  def test_it_names_the_test_case_and_writes_no_signature
    text, = written("helper_tests", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal [{ class: "ActionView::TestCase", by: Contracts::HelperTests::BY }], Contracts::HelperTests.helper_tests
  end

  # The gem reads the helper of a test of the very class the contract names.
  def test_the_class_is_the_one_the_gem_reads
    require_relative "../../../../../lib/sigfactory/signatures"
    assert_equal Sigfactory::Signatures::VIEW_TEST_CASE, Contracts::HelperTests::TEST_CASE
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { included: SEEN[:included].merge("CartTest" => "ShelfHelper") }
    assert_raises(RuntimeError) { written("helper_tests", text: BEFORE, sources: SOURCES, seen:) }
  end
end

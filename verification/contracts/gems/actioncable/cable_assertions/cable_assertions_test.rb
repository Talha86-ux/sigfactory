# frozen_string_literal: true

# What the cable assertion contract writes on a made-up run, and that it
# writes nothing when no conformance ran or when its conformance could not
# run on the gems of the lock, and stops the run when a case gave other
# values.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "cable_assertions"

class CableAssertionsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/action_cable/test_helper.rb" => { gem: "actioncable-0.0.0", sha256: "f" * 64 } }.freeze
  CASES = Contracts::CableAssertions::CASES

  def test_what_the_conformance_saw_writes_the_helper_and_the_test_case
    text, report = written("cable_assertions", text: BEFORE, sources: SOURCES, seen: { cases: CASES })
    assert text.start_with?(BEFORE)
    assert_includes text, "  def assert_broadcasts: (::String, ::Integer) ?{ () -> void } -> true\n"
    assert_includes text, "class ::ActionCable::TestCase < ::ActiveSupport::TestCase\n  include ::ActionCable::TestHelper\nend\n"
    assert report[:written]
  end

  def test_another_count_stops_the_run
    cases = CASES.merge("delta" => CASES.fetch("delta").merge("after" => 4))
    error = assert_raises(RuntimeError) { written("cable_assertions", text: BEFORE, sources: SOURCES, seen: { cases: }) }
    assert_match(/the conformance saw another value of cases than the contract is written for/, error.message)
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("cable_assertions", text: BEFORE)
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/action_cable/test_helper.rb of actioncable-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("cable_assertions", text: BEFORE, observations: { unresolved: reason })
  end
end

# frozen_string_literal: true

# What the assertion contract writes on a made-up run, and that it writes
# nothing when no conformance ran or when its conformance could not run
# on the gems of the lock, and stops the run when an assertion gave
# another outcome.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "assertion_calls"

class AssertionCallsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  # A made-up plan, for a run with no lock and no archives.
  PLAN = { lock: "0" * 64, sources: { "lib/minitest/assertions.rb" => { gem: "minitest-0.0.0", sha256: "f" * 64 } } }.freeze
  PASSED = Contracts::AssertionCalls::RESULTS
  FAILED = PASSED.keys.to_h { [_1, "raised"] }

  # The run has no archives to read, so the plan and the evidence of the
  # files are the made-up ones.
  module MadeUpPlan
    def plan(_lock, _cache) = PLAN
    def sources(_lock, _cache) = PLAN[:sources]
  end
  Contracts::AssertionCalls.singleton_class.prepend(MadeUpPlan)

  def test_what_the_conformance_saw_writes_the_four_assertions
    text, report = written("assertion_calls", text: BEFORE, observations: PLAN.merge(seen: { passed: PASSED, failed: FAILED }))
    assert text.start_with?(BEFORE)
    assert_includes text, "def assert_match: ((::Regexp | ::String), ::String?, ?::String?) -> ::MatchData\n"
    assert_includes text, "def assert_no_match: ((::Regexp | ::String), ::String?, ?::String?) -> true\n"
    assert report[:written]
  end

  def test_another_outcome_stops_the_run
    error = assert_raises(RuntimeError) do
      written("assertion_calls", text: BEFORE, observations: PLAN.merge(seen: { passed: PASSED.merge("assert_match" => "passed"), failed: FAILED }))
    end
    assert_equal "Different assertion conformance outcomes", error.message
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("assertion_calls", text: BEFORE)
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/minitest/assertions.rb of minitest-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("assertion_calls", text: BEFORE, observations: { unresolved: reason })
  end
end

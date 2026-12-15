# frozen_string_literal: true

# What the contract writes when its conformance saw each call give nil,
# and that it writes nothing when no conformance ran or when a call gave
# another value.

require "minitest/autorun"
require_relative "../../../contract_case"

class PerformAllLaterTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/active_job/enqueue_after_transaction_commit.rb" => { gem: "activejob-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = { results: { taken: nil, refused: nil, nested: nil, held: nil },
    jobs: { refused_error: "ActiveJob::EnqueueError", nested_enqueued: 3, held: [0, 1] } }.freeze

  def test_a_call_that_gives_nil_is_written
    text, report = written("perform_all_later", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE + <<~RBS, text
      module ::ActiveJob
        def self.perform_all_later: (*untyped) -> nil
      end
    RBS
    assert report[:written]
  end

  def test_a_call_that_gave_another_value_stops_the_contract
    seen = SEEN.merge(results: SEEN[:results].merge(nested: 3))
    error = assert_raises(RuntimeError) { written("perform_all_later", text: BEFORE, sources: SOURCES, seen:) }
    assert_includes error.message, "another value of results"
  end

  def test_a_held_job_that_reached_its_adapter_before_the_commit_stops_the_contract
    seen = SEEN.merge(jobs: SEEN[:jobs].merge(held: [1, 1]))
    error = assert_raises(RuntimeError) { written("perform_all_later", text: BEFORE, sources: SOURCES, seen:) }
    assert_includes error.message, "another value of jobs"
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("perform_all_later", text: BEFORE)
  end
end

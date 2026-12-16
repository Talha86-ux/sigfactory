# frozen_string_literal: true

# What the fixture reader contract does on a made-up run: it notes the
# sets the application holds and leaves the signatures as they are, since
# the gem declares the readers itself; the checker holds the uses its
# examples name; and it stops when no conformance ran or the conformance
# saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "fixture_readers"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../pipeline/chain"

class FixtureReadersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Crate\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/active_record/test_fixtures.rb" => { gem: "activerecord-0.0.0", sha256: "f" * 64 } }.freeze
  ROWS = [{ "accessor" => "crates", "model" => "Crate", "names" => ':big | "big"' }].freeze
  SEEN = Contracts::FixtureReaders::SEEN.transform_keys(&:to_sym)

  def facts(rows) = { "expansions" => { "fixture_sets" => rows } }

  def test_the_sets_are_noted_and_the_signatures_stay
    text, report = written("fixture_readers", text: BEFORE, sources: SOURCES, seen: SEEN, app_facts: facts(ROWS))
    assert_equal BEFORE, text
    assert_equal ["crates"], report[:sets]
  end

  def test_the_conformance_alone_never_supplies_a_set
    text, result = written("fixture_readers", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal "the application's facts were not read", result[:unresolved]
  end

  def test_the_checker_holds_the_uses_of_the_examples
    # The contract adds nothing to the signatures, since the gem ships
    # the readers, so the probe is asked as if it had written.
    text, report = written("fixture_readers", text: BEFORE, sources: SOURCES, seen: SEEN, app_facts: facts(ROWS))
    assert_equal 2, Contracts::FixtureReaders.probe(text, report.merge(written: true))
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("fixture_readers", text: BEFORE)
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = SEEN.merge(answers: SEEN[:answers].merge("none" => "NilClass"))
    assert_raises(RuntimeError) { written("fixture_readers", text: BEFORE, sources: SOURCES, seen:, app_facts: facts(ROWS)) }
  end
end

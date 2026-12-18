# frozen_string_literal: true

# What the controller results contract does on a made-up run: it leaves
# the signatures as they are, since the gem declares the types itself;
# the checker holds the uses its examples name; and it stops when no
# conformance ran or the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "controller_results"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../pipeline/chain"

class ControllerResultsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::ParcelsController\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/action_controller/metal/redirecting.rb" => { gem: "actionpack-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::ControllerResults::SEEN.transform_keys(&:to_sym)

  def test_the_signatures_stay
    text, = written("controller_results", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
  end

  def test_the_checker_holds_the_uses_of_the_examples
    text, report = written("controller_results", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal 1, Contracts::ControllerResults.probe(text, report.merge(written: true))
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("controller_results", text: BEFORE)
  end

  def test_a_redirect_that_gives_another_value_stops_the_run
    seen = SEEN.merge(redirect: ["/parcels", 302])
    assert_raises(RuntimeError) { written("controller_results", text: BEFORE, sources: SOURCES, seen:) }
  end
end

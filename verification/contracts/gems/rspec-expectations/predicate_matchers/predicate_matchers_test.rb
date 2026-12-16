# frozen_string_literal: true

# What the predicate matchers contract does on a made-up run: it leaves
# the signatures as they are, since the gem declares the names itself;
# the checker holds the uses its examples name; and it stops when no
# conformance ran or the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "predicate_matchers"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../pipeline/chain"

class PredicateMatchersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Crate\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/rspec/matchers.rb" => { gem: "rspec-expectations-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::PredicateMatchers::SEEN.transform_keys(&:to_sym)

  def test_the_signatures_stay
    text, = written("predicate_matchers", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
  end

  def test_the_checker_holds_the_uses_of_the_examples
    # The contract adds nothing to the signatures, since the gem writes
    # the types, so the probe is asked as if it had written.
    text, report = written("predicate_matchers", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal 1, Contracts::PredicateMatchers.probe(text, report.merge(written: true))
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("predicate_matchers", text: BEFORE)
  end

  def test_another_matcher_stops_the_run
    seen = SEEN.merge(matchers: SEEN[:matchers].merge("have_x" => "RSpec::Matchers::BuiltIn::BePredicate"))
    assert_raises(RuntimeError) { written("predicate_matchers", text: BEFORE, sources: SOURCES, seen:) }
  end
end

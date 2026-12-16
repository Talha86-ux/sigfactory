# frozen_string_literal: true

# What the blank literals contract writes on a made-up run, and that it
# writes nothing when no conformance ran or when the conformance saw
# another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "blank_literals"

class BlankLiteralsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { Contracts::BlankLiterals::FILE => { gem: "activesupport-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::BlankLiterals::SEEN.transform_keys(&:to_sym)

  def test_nil_false_and_true_get_their_literals
    text, report = written("blank_literals", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert report[:written]
    assert_includes text, "class ::NilClass\n  def blank?: () -> true\n  def present?: () -> false\nend\n"
    assert_includes text, "class ::FalseClass\n  def blank?: () -> true\n  def present?: () -> false\nend\n"
    assert_includes text, "class ::TrueClass\n  def blank?: () -> false\n  def present?: () -> true\nend\n"
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("blank_literals", text: BEFORE)
  end

  def test_another_answer_stops_the_run
    seen = SEEN.merge(gave: SEEN[:gave].merge("NilClass" => [false, true]))
    assert_raises(RuntimeError) { written("blank_literals", text: BEFORE, sources: SOURCES, seen:) }
  end
end

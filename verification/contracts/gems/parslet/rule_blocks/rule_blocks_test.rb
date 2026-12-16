# frozen_string_literal: true

# What the rule blocks contract writes on a made-up run, and that it
# writes nothing with no Parslet in the signatures, when no conformance
# ran, or when the conformance saw another answer. The shop has no
# parser, so its run never reaches the signatures.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "rule_blocks"

class RuleBlocksTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  PARSLET = "#{BEFORE}module ::Parslet::ClassMethods\nend\n".freeze
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/parslet.rb" => { gem: "parslet-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::RuleBlocks::SEEN.transform_keys(&:to_sym)

  def test_a_rule_block_runs_on_the_parser
    text, report = written("rule_blocks", text: PARSLET, sources: SOURCES, seen: SEEN)
    assert report[:written]
    assert_includes text, "module ::Parslet::ClassMethods\n  def rule: (untyped name, ?untyped opts) ?{ (instance) [self: instance] -> untyped } -> untyped\nend\n"
    assert_equal Contracts::RuleBlocks.assumptions, report[:assumptions]
  end

  def test_no_parslet_leaves_the_signatures_as_they_are
    text, = written("rule_blocks", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [PARSLET, { unresolved: "no conformance ran" }], written("rule_blocks", text: PARSLET)
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = SEEN.merge(self: SEEN[:self].merge("subclass" => false))
    assert_raises(RuntimeError) { written("rule_blocks", text: PARSLET, sources: SOURCES, seen:) }
  end
end

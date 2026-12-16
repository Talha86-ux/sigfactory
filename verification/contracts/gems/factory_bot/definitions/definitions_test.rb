# frozen_string_literal: true

# What the definitions contract does on a made-up run: it notes the
# attribute names the application's definition files call and leaves the
# signatures as they are, since the gem declares the types itself; the
# checker holds the uses its examples name; and it stops when no
# conformance ran or the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "definitions"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../pipeline/chain"

class DefinitionsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Crate\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/factory_bot/definition_proxy.rb" => { gem: "factory_bot-0.0.0", sha256: "f" * 64 } }.freeze
  ROWS = [{ "accessor" => "label" }, { "accessor" => "caption" }].freeze
  SEEN = Contracts::Definitions::SEEN.transform_keys(&:to_sym)

  def facts(rows) = { "expansions" => { "factory_attributes" => rows } }

  def test_the_attributes_are_noted_and_the_signatures_stay
    text, report = written("definitions", text: BEFORE, sources: SOURCES, seen: SEEN, app_facts: facts(ROWS))
    assert_equal BEFORE, text
    assert_equal %w[caption label], report[:attributes]
  end

  def test_the_conformance_alone_never_supplies_an_attribute
    text, result = written("definitions", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal "the application's facts were not read", result[:unresolved]
  end

  def test_the_checker_holds_the_uses_of_the_examples
    # The contract adds nothing to the signatures, since the gem writes
    # the types, so the probe is asked as if it had written.
    text, report = written("definitions", text: BEFORE, sources: SOURCES, seen: SEEN, app_facts: facts(ROWS))
    assert_equal 1, Contracts::Definitions.probe(text, report.merge(written: true))
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("definitions", text: BEFORE)
  end

  def test_another_self_of_a_block_stops_the_run
    seen = SEEN.merge(selves: SEEN[:selves].merge("attribute" => "FactoryBot::DefinitionProxy"))
    assert_raises(RuntimeError) { written("definitions", text: BEFORE, sources: SOURCES, seen:, app_facts: facts(ROWS)) }
  end
end

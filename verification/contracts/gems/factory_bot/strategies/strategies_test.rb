# frozen_string_literal: true

# What the strategies contract does on a made-up run: it notes what the
# application says of each factory and leaves the signatures as they
# are, since the gem declares the types itself; the checker holds the
# uses its examples name; and it stops when no conformance ran or the
# conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "strategies"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../pipeline/chain"

class StrategiesTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Crate\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/factory_bot/factory.rb" => { gem: "factory_bot-0.0.0", sha256: "f" * 64 } }.freeze
  CRATE = { "strategy" => "create", "names" => ":crate | \"crate\"", "model" => "Crate" }.freeze
  SEEN = Contracts::Strategies::SEEN.transform_keys(&:to_sym)

  def facts = { "expansions" => { "factory_saved" => [CRATE], "factory_saved_traited" => [], "factory_called_back" => [], "factory_called_back_traited" => [], "factory_unsaved" => [CRATE.merge("strategy" => "build")], "factory_unsaved_traited" => [] } }

  def test_the_factories_are_noted_and_the_signatures_stay
    text, report = written("strategies", text: BEFORE, sources: SOURCES, seen: SEEN, app_facts: facts)
    assert_equal BEFORE, text
    assert_equal({ "factory_saved" => ["create :crate | \"crate\""], "factory_saved_traited" => [], "factory_called_back" => [], "factory_called_back_traited" => [], "factory_unsaved" => ["build :crate | \"crate\""], "factory_unsaved_traited" => [] },
                 report[:factories])
  end

  def test_the_checker_holds_the_uses_of_the_examples
    text, report = written("strategies", text: BEFORE, sources: SOURCES, seen: SEEN, app_facts: facts)
    assert_equal 1, Contracts::Strategies.probe(text, report.merge(written: true))
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("strategies", text: BEFORE)
  end

  def test_a_record_create_does_not_save_stops_the_run
    seen = SEEN.merge(records: SEEN[:records].merge("create" => "SigfactoryCrate new"))
    assert_raises(RuntimeError) { written("strategies", text: BEFORE, sources: SOURCES, seen:, app_facts: facts) }
  end
end

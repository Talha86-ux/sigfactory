# frozen_string_literal: true

# What the delegated type contract writes on a made-up run: the readers of
# each listed class on a model the signatures hold, and nothing for a
# model they do not hold, when no conformance ran, or when the
# conformance saw another answer. The shop has no delegated_type, so its
# run never reaches the signatures.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "delegated_types"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class DelegatedTypesTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Shipment\nend\nclass ::Parcel\nend\nclass ::Letter\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/active_record/delegated_type.rb" => { gem: "activerecord-0.0.0", sha256: "f" * 64 } }.freeze
  LISTS = { "Shipment" => [{ "listed" => "Letter", "singular" => "letter" }, { "listed" => "Parcel", "singular" => "parcel" }],
            "Crate" => [{ "listed" => "Parcel", "singular" => "parcel" }] }.freeze
  SEEN = Contracts::DelegatedTypes::SEEN.transform_keys(&:to_sym).merge(lists: LISTS)

  def test_a_model_gets_a_predicate_and_a_reader_for_each_listed_class
    text, report = written("delegated_types", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert report[:written]
    assert_includes text, "class ::Shipment\n  def letter?: () -> bool\n  def letter: () -> ::Letter?\n  def parcel?: () -> bool\n  def parcel: () -> ::Parcel?\nend\n"
    refute_includes text, "class ::Crate"
    assert_equal Contracts::DelegatedTypes.assumptions, report[:assumptions]
  end

  def test_the_checker_holds_the_uses_of_the_examples
    text, report = written("delegated_types", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal 1, Contracts::DelegatedTypes.probe(text, report)
  end

  def test_no_list_leaves_the_signatures_as_they_are
    text, = written("delegated_types", text: BEFORE, sources: SOURCES, seen: SEEN.merge(lists: {}))
    assert_equal BEFORE, text
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("delegated_types", text: BEFORE)
  end

  def test_another_answer_of_the_gems_stops_the_run
    answers = SEEN[:answers].merge("sack" => [true, "NilClass", false, "NilClass", "SigfactorySack"])
    assert_raises(RuntimeError) { written("delegated_types", text: BEFORE, sources: SOURCES, seen: SEEN.merge(answers:)) }
  end
end

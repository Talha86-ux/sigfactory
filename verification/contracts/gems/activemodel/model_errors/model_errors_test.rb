# frozen_string_literal: true

# What the errors contract writes on a made-up run, that the checker holds
# the uses its examples name against that text, and that it writes
# nothing when no conformance ran, or when the conformance saw another
# answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "model_errors"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class ModelErrorsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "module ::ActiveModel\nend\nclass ::ActiveModel::Errors\nend\nmodule ::ActiveModel::Validations\nend\n"
  SEEN = Contracts::ModelErrors::SEEN.transform_keys(&:to_sym)
  SOURCES = { "lib/active_model/validations.rb" => { gem: "activemodel-0.0.0", sha256: "f" * 64 } }.freeze

  def test_validations_gives_the_errors_of_the_record
    text, report = written("model_errors", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert report[:written]
    assert_includes text, "module ::ActiveModel::Validations\n  def errors: () -> ::ActiveModel::Errors\nend\n"
    assert_equal Contracts::ModelErrors.assumptions, report[:assumptions]
  end

  def test_the_checker_holds_the_uses_of_the_examples
    text, report = written("model_errors", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal 1, Contracts::ModelErrors.probe(text, report)
  end

  def test_no_validations_module_writes_nothing
    before = "module ::ActiveModel\nend\n"
    text, = written("model_errors", text: before, sources: SOURCES, seen: SEEN)
    assert_equal before, text
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("model_errors", text: BEFORE)
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = SEEN.merge(dup_shares: true)
    assert_raises(RuntimeError) { written("model_errors", text: BEFORE, sources: SOURCES, seen:) }
  end
end

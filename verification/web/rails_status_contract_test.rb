# frozen_string_literal: true

require "minitest/autorun"
require_relative "rails_status_contract"

class RailsStatusContractTest < Minitest::Test
  OBSERVATION = {
    "table" => [["ok", 200], ["unprocessable_content", 422]],
    "obsolete" => [["payload_too_large", 413]],
    "rack" => "rack-3.2.9",
    "unprocessable_content" => "unprocessable_content",
    "symbols" => [
      { "symbol" => "nope", "rack_status_code" => { "outcome" => "argument_error" }, "head" => { "outcome" => "argument_error" } },
      { "symbol" => "not_a_status", "rack_status_code" => { "outcome" => "argument_error" }, "head" => { "outcome" => "argument_error" } }
    ]
  }.freeze

  def test_both_signatures_read_back_with_the_renamed_name_first
    literals = RailsStatusContract.literals(RailsStatusContract.rbs(OBSERVATION))
    assert_equal %w[unprocessable_entity ok unprocessable_content], literals.fetch("ActionDispatch::Response.rack_status_code")
    assert_equal literals.fetch("ActionDispatch::Response.rack_status_code"), literals.fetch("ActionController::Head#head")
  end

  def test_a_head_without_its_options_is_refused
    text = RailsStatusContract.rbs(OBSERVATION).sub(" status, ?untyped options) -> true", " status) -> true")
    assert_raises(RuntimeError) { RailsStatusContract.literals(text) }
  end

  def test_an_older_rack_is_refused
    assert_raises(RuntimeError) { RailsStatusContract.check_observation(OBSERVATION.merge("rack" => "rack-3.0.9")) }
  end

  def test_nil_enters_the_certificate_as_nil
    assert_equal ".nil", RailsStatusContract.argument({ "argument" => "nil", "to_i" => 0 })
  end
end

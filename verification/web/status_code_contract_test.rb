# frozen_string_literal: true

require "minitest/autorun"
require_relative "status_code_contract"

class StatusCodeContractTest < Minitest::Test
  OBSERVATION = {
    "gem" => "rack-3.2.9", "file" => "lib/rack/utils.rb", "line" => 674, "method_sha256" => "0",
    "table" => [["ok", 200], ["not_found", 404]],
    "obsolete" => [["unprocessable_entity", 422]],
    "symbols" => [
      { "symbol" => "ok", "outcome" => "value", "code" => 200 },
      { "symbol" => "unprocessable_entity", "outcome" => "deprecated", "code" => 422 },
      { "symbol" => "nope", "outcome" => "argument_error" }
    ],
    "convertible" => [{ "to_i" => -1, "outcome" => "value", "code" => -1 }]
  }.freeze

  def test_the_written_signature_reads_back_as_the_table
    text = StatusCodeContract.rbs(OBSERVATION)
    assert_includes text, "def self.status_code: (::_ToI | :ok | :not_found) -> ::Integer"
    assert_equal %w[ok not_found], StatusCodeContract.literals(text)
  end

  def test_a_signature_of_another_shape_is_refused
    wide = StatusCodeContract.rbs(OBSERVATION).sub("(::_ToI | :ok | :not_found)", "(::_ToI | ::Symbol)")
    assert_raises(RuntimeError) { StatusCodeContract.literals(wide) }
    loose = StatusCodeContract.rbs(OBSERVATION).sub("-> ::Integer", "-> untyped")
    assert_raises(RuntimeError) { StatusCodeContract.literals(loose) }
    extra = StatusCodeContract.rbs(OBSERVATION).sub("::Integer\n", "::Integer\n    def self.other: () -> void\n")
    assert_raises(RuntimeError) { StatusCodeContract.literals(extra) }
  end

  def test_the_certificate_holds_each_observed_outcome
    lean = StatusCodeContract.certificate(OBSERVATION, %w[ok not_found])
    assert_includes lean, %{def literals : List String := ["ok", "not_found"]}
    assert_includes lean, %{(.sym "unprocessable_entity", .deprecated 422)}
    assert_includes lean, %{(.sym "nope", .argumentError)}
    assert_includes lean, "(.toI (-1), .value (-1))"
  end

  def test_only_plain_names_enter_the_lean_source
    assert_raises(RuntimeError) { StatusCodeContract.lean_string(%(ok", "x)) }
  end
end

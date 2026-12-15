# frozen_string_literal: true

# The run switches its rounds to scarp only when this finds nothing, so a
# decision that differs, or that one side alone made, must always show.
require "minitest/autorun"
require "tmpdir"
require "json"
require "hegel"
require_relative "results_diff"

class ResultsDiffTest < Minitest::Test
  include Hegel::Syntax::Methods

  def document(methods: [], variables: [], parameters: [])
    { "key" => "k", "methods" => methods, "variables" => variables, "parameters" => parameters }
  end

  def method_row(name, type, singleton: false, reason: nil)
    { "owner" => "Order", "name" => name, "singleton" => singleton, "type" => type, "reason" => reason }
  end

  def variable_row(name, type, reason: nil)
    { "owner" => "Order", "name" => name, "type" => type, "reason" => reason }
  end

  def test_same_differs_and_one_side_alone_per_method_and_variable
    steep = document(
      methods: [method_row("total", "::Integer"), method_row("label", "::String"), method_row("build", nil, singleton: true, reason: "no call"),
                method_row("gone", "::Symbol")],
      variables: [variable_row("@note", "::String"), variable_row("@count", nil, reason: "read first")]
    )
    scarp = document(
      methods: [method_row("total", "::Integer"), method_row("label", "::String?"), method_row("build", nil, singleton: true, reason: "no call"),
                method_row("extra", "bool")],
      variables: [variable_row("@note", "::String"), variable_row("@count", nil, reason: "never written"), variable_row("@new", "::Integer")]
    )
    lines = ResultsDiff.differences(steep, scarp).map { ResultsDiff.line(*_1) }
    assert_equal [
      "only scarp methods Order#extra: bool",
      "only steep methods Order#gone: ::Symbol",
      "differs methods Order#label: steep ::String / scarp ::String?",
      "differs variables Order @count: steep untyped (read first) / scarp untyped (never written)",
      "only scarp variables Order @new: ::Integer"
    ], lines
  end

  def test_the_summary_counts_each_kind_and_the_command_prints_the_lines
    Dir.mktmpdir do |dir|
      File.write("#{dir}/steep.json", JSON.generate(document(methods: [method_row("total", "::Integer")])))
      File.write("#{dir}/scarp.json", JSON.generate(document(methods: [method_row("total", "::Float")])))
      out, = capture_io { assert_equal 0, ResultsDiff.main(["#{dir}/steep.json", "#{dir}/scarp.json", "--summary", "#{dir}/summary.json"]) }
      assert_equal "differs methods Order#total: steep ::Integer / scarp ::Float\n", out
      summary = JSON.parse(File.read("#{dir}/summary.json"))
      refute summary["same"]
      assert_equal({ "steep" => 1, "scarp" => 1, "differs" => 1, "only_steep" => 0, "only_scarp" => 0 }, summary.dig("counts", "methods"))
      assert_equal 0, summary.dig("counts", "parameters", "steep")
    end
  end

  def test_a_name_decided_twice_is_refused
    rows = [method_row("total", "::Integer"), method_row("total", "::Float")]
    assert_raises(RuntimeError) { ResultsDiff.differences(document(methods: rows), document) }
  end

  # A document against itself is the same, and swapping the sides swaps
  # which side alone made a decision, whatever the decisions are.
  def test_the_sides_are_symmetric
    types = ["::Integer", "::String", nil]
    Hegel.test(test_cases: 100, seed: 3) do |tc|
      draw = lambda do
        tc.draw(arrays(integers(min_value: 0, max_value: 5), max_size: 6)).uniq.map do |n|
          method_row("m#{n}", tc.draw(sampled_from(types)), reason: "r")
        end
      end
      left = document(methods: draw.call)
      right = document(methods: draw.call)
      assert_empty ResultsDiff.differences(left, left)
      forward = ResultsDiff.differences(left, right)
      backward = ResultsDiff.differences(right, left).map { |kind, name, a, b| [kind, name, b, a] }
      assert_equal forward, backward
    end
  end
end

# frozen_string_literal: true

# The switch can move calls and leave duplicate messages. A reviewer
# needs the unmatched copies, while the run document needs only counts.
require "minitest/autorun"
require "tmpdir"
require "hegel"
require_relative "check_counts"

class CheckCountsTest < Minitest::Test
  include Hegel::Syntax::Methods

  def row(n)
    { "path" => "shop.rb", "id" => "Ruby::NoMethod", "message" => "missing price", "line" => n }
  end

  def test_matching_spends_each_copy_once_and_ignores_positions
    Hegel.test(test_cases: 100, seed: 5) do |tc|
      a, b = Array.new(2) { tc.draw(integers(min_value: 0, max_value: 20)) }
      rows = Array.new(a) { row(_1) }
      other = Array.new(b) { row(100 + _1) }
      assert_equal rows.drop(b), CheckCounts.extra(rows, other)
      assert_equal other.drop(a), CheckCounts.extra(other, rows)
    end
  end

  def test_the_run_gets_counts_and_only_the_artifact_gets_the_changes
    Dir.mktmpdir do |dir|
      before = "#{dir}/before"
      after = "#{dir}/after"
      results = "#{dir}/results"
      added = [row(3).merge("id" => "Other"), row(4).merge("path" => "item.rb"), row(5).merge("message" => "missing cost")]
      File.write(before, [row(1), row(2)].map(&:to_json).join("\n"))
      File.write(after, [row(8), *added].map(&:to_json).join("\n"))
      File.write(results, JSON.generate(parameters: [{ type: "::String" }, { type: nil, reason: "no call" }, { type: nil, reason: "no call" }]))
      File.write("#{dir}/summary.json", '{"renamable":2}')
      CheckCounts.write(dir, before, after, results)
      summary = JSON.parse(File.read("#{dir}/summary.json"))
      assert_equal 2, summary["renamable"]
      assert_equal [2, 4, 1, 3], [summary.dig("check", "before", "places"), *summary.fetch("check").values_at("places", "removed", "added")]
      assert_equal({ "typed" => 1, "untyped" => 2, "reasons" => { "no call" => 2 } }, summary["parameters"])
      refute_includes summary.to_json, "missing price"
      assert_equal({ "removed" => [row(2)], "added" => added }, JSON.parse(File.read("#{dir}/changes.json")))
    end
  end
end

# frozen_string_literal: true

# Check what survives a comparison when a job is missing or two shop
# methods have a blocker at the same place.
require "minitest/autorun"
require "tmpdir"
require_relative "comparisons"
require_relative "check_counts"

class ComparisonsTest < Minitest::Test
  def test_the_check_counts_places_and_lines_from_one_run
    first = { "finding_id" => "shop.rb:2:4" }
    later = { "folded_into" => "shop.rb:2:4" }
    assert_equal({ "places" => 4, "lines" => 2, "groups" => 1 }, CheckCounts.count([first, {}, later, later]))
    assert_raises(RuntimeError) { CheckCounts.count([later]) }
  end

  def test_only_the_same_method_at_the_same_place_matches
    Dir.mktmpdir do |root|
      %w[off on].each do |setting|
        folder = File.join(root, "comparison-shop-shipped-#{setting}")
        Dir.mkdir(folder)
        File.write("#{folder}/summary.json", "{}")
        File.write("#{folder}/controller_variables.json", "[]") if setting == "on"
        reason = setting == "off" ? "the receiver is untyped" : "the call goes through the interface _Item, and an object may stand behind it"
        names = setting == "off" ? %w[price price] : %w[price cost]
        File.write("#{folder}/blockers.jsonl", names.each_with_index.map { |name, i| JSON.generate([name, "shop.rb", i, reason]) }.join("\n"))
      end
      results = Comparisons.collect(root, "shop")
      assert_equal %w[shipped-off shipped-on], results.keys
      refute results["shipped-off"].key?("controller_variables")
      assert_equal [], results["shipped-on"]["controller_variables"]
      assert_equal [["shop.rb", 0, "_Item"]], results["shipped-on"]["interface_matches"]
    end
  end

  def test_each_templates_setting_keeps_its_own_summary
    Dir.mktmpdir do |root|
      { "templates" => 1, "templates-on" => 2 }.each do |mode, free|
        folder = File.join(root, "comparison-shop-#{mode}")
        Dir.mkdir(folder)
        File.write("#{folder}/summary.json", JSON.generate("free_renamable" => free))
      end
      results = Comparisons.collect(root, "shop")
      assert_equal({ "templates" => 1, "templates-on" => 2 }, results.transform_values { _1["free_renamable"] })
    end
  end
end

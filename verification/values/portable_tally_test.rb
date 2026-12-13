# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_tally"

class PortableTallyTest < Minitest::Test
  SOURCE = <<~SOURCE
    class Basket
      def summarize(items)
        return [] if items.empty?
        counts = items.tally
        return [] if counts.size == 1 && items.size > 1
        labels = []
        winner, count = counts.max_by { |_name, n| n }
        labels
      end
    end
  SOURCE

  def annotate(source)
    file = "app/models/basket.rb"
    original = { file => source.freeze }
    rows = [{ owner: "Basket", path: file, helper: "summarize", input: "::Array[::String]" }]
    copies, report = PortableTally.annotate(original, rows)
    assert_equal source, original[file]
    assert_equal source.lines.size, copies[file].lines.size
    [copies.fetch(file), report[:facts]]
  end

  def test_nonempty_path
    text, facts = annotate(SOURCE)
    assert_equal 1, facts.size
    assert_equal %w[winner count], facts.first[:variables]
    assert_includes text, "count = counts.max_by { |_name, n| n } #: [::String, ::Integer]"
  end

  def test_declines_unproven_cases
    [
      SOURCE.sub(" if items.empty?", ""),
      SOURCE.sub("items.empty?", "items.nil?"),
      SOURCE.sub("items.tally", "items.to_h"),
      SOURCE.sub("labels = []", "counts.clear"),
      SOURCE.sub("counts.size == 1", "counts.delete('a')"),
      SOURCE.sub("|_name, n| n", "|_name, n| missing(n)"),
      SOURCE.sub("{ |_name, n| n }", "{ |_name, n| n } # note")
    ].each do |source|
      text, facts = annotate(source)
      assert_empty facts
      assert_equal source, text
    end
  end
end

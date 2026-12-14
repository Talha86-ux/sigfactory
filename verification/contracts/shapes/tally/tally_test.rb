# frozen_string_literal: true

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "tally"

class TallyTest < Minitest::Test
  include Contracts::ContractCase

  FILE = "app/models/basket.rb"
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
  # What the module that this contract was moved from gave for SOURCE.
  NOTED = SOURCE.sub("count = counts.max_by { |_name, n| n }\n", "count = counts.max_by { |_name, n| n } #: [::String, ::Integer]\n")
  ROWS = [{ owner: "Basket", path: FILE, helper: "summarize", input: "::Array[::String]" }].freeze

  def annotate(source, rows: ROWS)
    checked = { FILE => source.freeze }
    text, report = written("tally", text: "class ::Basket\nend\n", report: { contracts: { objects: { rows: } } }, checked:)
    assert_equal "class ::Basket\nend\n", text
    annotated = Contracts.annotated(checked, report.fetch(:annotations, []))
    assert_equal source, checked[FILE]
    assert_equal source.lines.size, annotated[FILE].lines.size
    [annotated.fetch(FILE), report]
  end

  def test_nonempty_path
    text, report = annotate(SOURCE)
    assert_equal NOTED, text
    assert_equal [{ path: FILE, line: 7, note: "#: [::String, ::Integer]" }], report.fetch(:annotations)
    assert_equal [%w[winner count]], report.fetch(:facts).map { _1[:variables] }
    assert_equal Contracts::Tally.assumptions, report.fetch(:assumptions)
  end

  def test_a_row_twice_puts_one_note
    text, report = annotate(SOURCE, rows: ROWS * 2)
    assert_equal NOTED, text
    assert_equal 1, report.fetch(:facts).size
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
      text, report = annotate(source)
      assert_equal source, text
      assert_equal({ facts: [] }, report)
    end
  end

  def test_an_element_of_another_type_gets_no_note
    text, report = annotate(SOURCE, rows: [ROWS.first.merge(input: "::Array[::Float]")])
    assert_equal [SOURCE, { facts: [] }], [text, report]
  end
end

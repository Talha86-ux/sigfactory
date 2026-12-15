# frozen_string_literal: true

# Holds the calls of column_writers_conformance.rb to the cases that
# ColumnWriters.lean prints, on made-up models with no Active Record: a
# model whose writers store and return the value passes, and one whose
# writer stores the right value and returns something else does not, nor
# one that keeps the old value when handed nil.

require "minitest/autorun"
require "open3"
require_relative "column_writer_calls"

class ColumnWriterCallsTest < Minitest::Test
  LEAN = File.expand_path("ColumnWriters.lean", __dir__)

  # A record of a made-up table with the two columns of the conformance.
  def self.model(&writers)
    Class.new do
      define_method(:initialize) do |start = {}|
        @values = { "label" => nil, "count" => nil }
        start.each { |key, value| @values[key.to_s] = value }
      end
      define_method(:attributes) { @values.dup }
      define_method(:label) { @values["label"] }
      define_method(:count) { @values["count"] }
      define_method(:store) { |key, value| @values[key] = value }
      class_eval(&writers)
    end
  end

  PLAIN = model do
    def label=(value)
      store("label", value)
    end
    def count=(value)
      store("count", value)
    end
  end

  # Ruby still gives the assigned value for `record.label = "built"`,
  # whatever this writer returns.
  RETURNS_SELF = model do
    def label=(value)
      store("label", value)
      self
    end
    def count=(value)
      store("count", value)
    end
  end

  KEEPS_ON_NIL = model do
    def label=(value)
      store("label", value) unless value.nil?
    end
    def count=(value)
      store("count", value)
    end
  end

  def model_cases
    @model_cases ||= begin
      printed, errors, status = Open3.capture3("lean", "--run", LEAN)
      assert status.success?, errors
      printed.lines(chomp: true).to_h { _1.split(" ", 2) }
    end
  end

  def differing(model)
    ColumnWriterCalls::CASES.filter_map do |name, (start, column, value)|
      name unless ColumnWriterCalls.answer(model, start, column, value) == model_cases.fetch(name)
    end
  end

  def test_the_model_prints_every_case
    assert_equal ColumnWriterCalls::CASES.keys.sort, model_cases.keys.sort
  end

  def test_writers_that_store_and_return_the_value_match_the_model
    assert_empty differing(PLAIN)
  end

  def test_a_writer_that_returns_something_else_differs
    record = RETURNS_SELF.new
    assert_equal "built", (record.label = "built")
    assert_equal %w[label_built label_cleared label_empty], differing(RETURNS_SELF).sort
  end

  def test_a_writer_that_keeps_the_old_value_on_nil_differs
    assert_equal %w[label_cleared], differing(KEEPS_ON_NIL)
  end

  def test_nil_and_the_empty_string_are_told_apart
    refute_equal model_cases.fetch("label_empty"), ColumnWriterCalls.answer(PLAIN, {}, :label, nil)
  end
end

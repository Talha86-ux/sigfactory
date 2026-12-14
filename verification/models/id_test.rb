# frozen_string_literal: true

# Exercise both syntax guards and the boundary between Lean and Ruby.
require "minitest/autorun"
require_relative "id_signatures"
require_relative "id_conformance"

class IdTest < Minitest::Test
  def factory(source)
    tree = Prism.parse(source)
    assert tree.success?
    IdSignatures.factory?(tree.value.statements.body.first)
  end

  def test_only_identity_forwarding
    assert factory("def self.[](v) = new(v)")
    ["def self.[](x) = new(x.to_i)", "def self.[](v) = Other.new(v)",
     "def self.[](x, y) = new(x)", "def self.[](n = 1) = new(n)",
     "def self.[](n) = new(n) {}", "def [](n) = new(n)"].each { refute factory(_1) }
  end

  def test_does_not_guess_between_duplicate_headers
    assert_raises(RuntimeError) { IdSignatures.replace("", "key", "typed") }
    assert_raises(RuntimeError) { IdSignatures.replace("key key", "key", "typed") }
  end

  def test_matrix_requires_both_codecs_and_every_input
    matrix = (0..99).map { |n| format("0%02d %d error", n, n) }
    expected = IdConformance.expected(matrix)
    rows = %w[Customer::Id Order::Id].map { { "key" => _1, "matrix" => expected.map(&:dup) } }
    assert_equal 100, IdConformance.compare(expected, rows)[:rejected]
    assert_raises(RuntimeError) { IdConformance.expected(matrix.drop(1)) }
    assert_raises(RuntimeError) { IdConformance.compare(expected, rows.take(1)) }
    rows.last["matrix"].first["decoded"] = 0
    assert_raises(RuntimeError) { IdConformance.compare(expected, rows) }
  end
end

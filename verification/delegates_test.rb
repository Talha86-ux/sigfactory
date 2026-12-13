# frozen_string_literal: true

# Ensure partial evidence cannot grant a positional contract.
require "minitest/autorun"
require_relative "delegates"

class DelegatesTest < Minitest::Test
  def row(params, wrapper = Delegates::FORWARD)
    { "wrapper" => { "parameters" => wrapper }, "target" => { "parameters" => params } }
  end

  def test_first_rejected_call
    assert_equal 0, Delegates.analyze(row([%w[req x]])).fetch(:first_rejected)
    assert_equal 1, Delegates.analyze(row([])).fetch(:first_rejected)
    assert_equal 2, Delegates.analyze(row([%w[opt x], %w[block b]])).fetch(:first_rejected)
    assert_nil Delegates.analyze(row([%w[rest args]])).fetch(:first_rejected)
    assert_equal [0, 1, true, 1], Delegates.shape([%w[opt x], %w[rest args], %w[req y]])
  end

  def test_incomplete_or_overridden
    assert_equal "overridden", Delegates.analyze(row([]).merge("override" => {})).fetch(:reason)
    assert_equal "missing", Delegates.analyze({}).fetch(:reason)
    assert_equal "wrapper changed", Delegates.analyze(row([], [%w[req arg]])).fetch(:reason)
    assert_nil Delegates.analyze(row([%w[req value]], [%w[req arg]])).fetch(:first_rejected)
    %w[keyrest key keyreq nokey].each { |k| refute Delegates.analyze(row([[k]])).key?(:shape) }
    assert_nil Delegates.shape([%w[block b], %w[req x]])
  end
end

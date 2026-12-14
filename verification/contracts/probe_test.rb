# frozen_string_literal: true

# Holds a contract's examples to the checker: a use that must pass and a
# use that must fail are both run, and examples that name the wrong
# refusals stop the run. The signatures are made up.

require "minitest/autorun"
require_relative "../application/portable"

class ProbeTest < Minitest::Test
  SIGNATURES = "module ::ParcelPost\nend\nclass ::ParcelPost::Stamp\n  def code: () -> ::String\nend\n" \
    "class ::ParcelPost::Counter\n  def stamp_count: () -> ::Integer\nend\n"

  def test_the_checker_takes_and_refuses_the_uses_as_named
    probe = Contracts::Probe.new("StampReader")
    probe.accepts "stamp.code", stamp: "::ParcelPost::Stamp", as: "::String"
    probe.accepts "stamp.code", stamp: "::ParcelPost::Stamp", as: "::String | ::Integer"
    probe.refuses "stamp.code", stamp: "::ParcelPost::Stamp", as: "::Integer"
    probe.refuses "stamp.code(1)", stamp: "::ParcelPost::Stamp", as: "::String", because: "Ruby::UnexpectedPositionalArgument"
    assert_equal 2, probe.run(SIGNATURES)
  end

  def test_a_use_that_is_not_refused_as_named_stops_the_run
    probe = Contracts::Probe.new("StampReader")
    probe.refuses "stamp.code", stamp: "::ParcelPost::Stamp", as: "::String"
    assert_match(/did not refuse exactly the uses/, assert_raises(RuntimeError) { probe.run(SIGNATURES) }.message)
  end

  # A use can be a call of a method that the probe's own class inherits.
  def test_the_uses_can_sit_in_a_class_that_inherits
    probe = Contracts::Probe.new("StampCount")
    probe.inherits "::ParcelPost::Counter"
    probe.accepts "stamp_count", as: "::Integer"
    probe.refuses "stamp_count", as: "::String"
    assert_equal 1, probe.run(SIGNATURES)
  end

  def test_no_use_is_no_run
    assert_equal 0, Contracts::Probe.new("StampReader").run("class ::Open\n")
  end
end

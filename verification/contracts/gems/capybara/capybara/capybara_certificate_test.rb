# frozen_string_literal: true

# Holds the certificate of the Capybara contract to what it is for: Lean
# accepts the returns the locked bodies give, and refuses a return that
# the RBS changed, also one the generator turned untyped, which no check
# of the report would see. Each case runs `certify` and Lean on a made-up
# output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "capybara_case"

class CapybaraCertificateTest < Minitest::Test
  include Contracts::ContractCase

  DSL = CapybaraCase::METHODS.fetch("dsl")

  def accepted(signatures: CapybaraCase::WRITTEN, dsl: DSL) = certified("capybara", report: { dsl: }, signatures:)

  def test_the_written_returns_are_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_return_changed_in_the_rbs_is_refused
    taken, printed = accepted(signatures: CapybaraCase::WRITTEN.sub("def page: () -> ::Capybara::Session", "def page: () -> ::String"))
    refute taken
    assert_includes printed, "is false"
  end

  # A return the generator lost is untyped in what it writes, and the
  # model still says what the locked body gives.
  def test_a_return_turned_untyped_is_refused
    refute accepted(signatures: CapybaraCase::WRITTEN.gsub("-> ::Capybara::Node::Element?", "-> untyped")).first
  end

  def test_a_misspelling_that_the_conformance_listed_is_not_certified
    assert_raises(RuntimeError) { accepted(dsl: DSL + ["visitt"]) }
  end

  def test_a_dsl_method_that_the_rbs_lost_is_not_certified
    assert_raises(RuntimeError) { accepted(signatures: CapybaraCase::WRITTEN.sub(/^  def text: .*\n(?=  def using_wait_time)/, "").sub(/^  def text: .*\n(?=  def using_wait_time)/, "")) }
  end
end

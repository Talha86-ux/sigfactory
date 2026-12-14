# frozen_string_literal: true

# What the contract writes for a made-up run whose test helper includes
# the DSL, as the module it was moved from wrote it, and that it writes
# nothing without the include or without a conformance. The shop holds no
# Capybara, so the shop pipeline does not run this contract; this test
# holds its bytes. The uses of `examples` run against those bytes too.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "capybara_case"

class CapybaraTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::ActionDispatch::IntegrationTest\nend\n"
  HELPER = { "test/test_helper.rb" => "class ActionDispatch::IntegrationTest\n  include Capybara::DSL\nend\n" }.freeze
  METHODS = CapybaraCase::METHODS
  RETURNS = Contracts::Capybara::OBSERVED.merge("visit" => "Array").freeze
  # The evidence of the locked files, as a run on a lock would give it.
  SOURCES = Contracts::Capybara.premises.fetch("capybara").keys.to_h { [_1, { "gem" => "capybara-0.0.0", "sha256" => "0" * 64, "lines" => [1] }] }.freeze
  PLAN = { "lock" => "0" * 64, "sources" => SOURCES }.freeze
  WRITTEN = CapybaraCase::WRITTEN

  # A run with a lock, in place of a lock and a cache of gem archives that
  # a test does not have: the contract stands on SOURCES.
  def on_a_lock
    Contracts::Capybara.define_singleton_method(:sources) { |*| SOURCES }
    Contracts::Capybara.define_singleton_method(:plan) { |*| PLAN }
    yield
  ensure
    Contracts::Capybara.singleton_class.remove_method(:sources)
    Contracts::Capybara.singleton_class.remove_method(:plan)
  end

  def observations(returns: RETURNS) = PLAN.merge("seen" => { "returns" => returns, "methods" => METHODS }, "checks" => 2)

  def test_a_helper_that_includes_the_dsl_gives_the_dsl
    text, report = on_a_lock { written("capybara", text: BEFORE, files: HELPER, observations:) }
    assert_equal WRITTEN, text
    assert_equal({ "session" => 20, "element" => 3, "result" => 3, "dsl" => 21 }, report[:methods])
    assert_equal "Array", report[:visit]
    assert_equal 4, report[:assumptions].size
  end

  def test_a_helper_without_the_include_adds_nothing
    files = { "test/test_helper.rb" => "class ActionDispatch::IntegrationTest\nend\n" }
    assert_equal [BEFORE, { unresolved: "the test helper does not include Capybara::DSL" }],
      written("capybara", text: BEFORE, files:, observations:)
  end

  def test_no_conformance_adds_nothing
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("capybara", text: BEFORE, files: HELPER)
  end

  def test_a_bundle_with_no_capybara_adds_nothing
    reason = "the bundle holds no capybara-0.0.0"
    assert_equal [BEFORE, { unresolved: reason }],
      written("capybara", text: BEFORE, files: HELPER, observations: { unresolved: reason })
  end

  def test_other_returns_stop_the_run
    returns = RETURNS.merge("check" => "NilClass")
    assert_raises(RuntimeError) { on_a_lock { written("capybara", text: BEFORE, files: HELPER, observations: observations(returns:)) } }
  end

  def test_include_is_read_only_from_the_class_body
    contract = Contracts::Capybara
    assert contract.included?("module ActionDispatch\n  class IntegrationTest\n    include Capybara::DSL\n  end\nend\n")
    assert contract.included?("class ActionDispatch::IntegrationTest\n  include ::Capybara::DSL\nend\n")
    refute contract.included?("class ActionDispatch::IntegrationTest\n  def around\n    include Capybara::DSL\n  end\nend\n")
    refute contract.included?("class ActionDispatch::IntegrationTest\n  if true\n    include Capybara::DSL\n  end\nend\n")
    refute contract.included?("class OtherTest\n  include Capybara::DSL\nend\n")
    refute contract.included?("class ActionDispatch::IntegrationTest\nend\n")
  end

  # The probe runs at the end of the pipeline on the signatures after the
  # contract. These are made up, with the integration test class that a
  # run declares before the contract.
  def test_the_examples_hold_on_the_written_signatures
    require_relative "../../../../application/portable"
    report = { written: true, dsl: METHODS.fetch("dsl") }
    assert_equal 5, Contracts::Capybara.probe("module ::ActionDispatch\nend\n#{WRITTEN}", report)
  end
end

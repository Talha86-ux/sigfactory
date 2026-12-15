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
  # The evidence of the locked files, with what the blocks read from the
  # class bodies.
  ALIASES = { "lib/capybara/session.rb" => [%w[reset_session! reset!], %w[within_element within]],
    "lib/capybara/node/actions.rb" => [%w[click_on click_link_or_button]],
    "lib/capybara/node/finders.rb" => [%w[find_all all]],
    "lib/capybara/node/matchers.rb" => [%w[has_content? has_text?], %w[has_no_content? has_no_text?]] }.freeze
  SOURCES = Contracts::Capybara.premises.fetch("capybara").keys.to_h do |path|
    [path, { "gem" => "capybara-0.0.0", "sha256" => "0" * 64, "lines" => [1], aliases: ALIASES.fetch(path, []) }]
  end.freeze
  WRITTEN = CapybaraCase::WRITTEN

  def seen(returns: RETURNS) = { "returns" => returns, "methods" => METHODS }

  def test_a_helper_that_includes_the_dsl_gives_the_dsl
    text, report = written("capybara", text: BEFORE, files: HELPER, sources: SOURCES, seen:)
    assert_equal WRITTEN, text
    assert_equal({ "session" => 20, "element" => 3, "result" => 3, "dsl" => 21 }, report[:methods])
    assert_equal "Array", report[:visit]
    assert_equal 4, report[:assumptions].size
  end

  def test_a_name_whose_alias_the_body_does_not_write_is_left_untyped
    sources = SOURCES.merge("lib/capybara/node/finders.rb" => SOURCES.fetch("lib/capybara/node/finders.rb").merge(aliases: []))
    methods = METHODS.transform_values { _1 - ["find_all"] }
    text, report = written("capybara", text: BEFORE, files: HELPER, sources:, seen: { "returns" => RETURNS, "methods" => methods })
    refute_includes text, "def find_all"
    assert_includes text, "def all: (*untyped, **untyped) ?{ (untyped) -> untyped } -> ::Capybara::Result"
    assert_equal ["find_all"], report[:absent]
  end

  def test_the_forwarding_is_read_from_the_class_body
    dsl = "module Capybara\n  module DSL\n    Session::DSL_METHODS.each do |method|\n      class_eval <<~METHOD, __FILE__, __LINE__ + 1\n" \
          "        def \#{method}(...)\n          page.method(\"\#{method}\").call(...)\n        end\n      METHOD\n    end\n  end\nend\n"
    line = 'page.method("#{method}").call(...)'
    assert Contracts::Capybara.forwards?(dsl, "Capybara::DSL", "Session::DSL_METHODS", line)
    refute Contracts::Capybara.forwards?(dsl.sub(line, "page.send(method)"), "Capybara::DSL", "Session::DSL_METHODS", line)
    refute Contracts::Capybara.forwards?(dsl, "Capybara::DSL", "NODE_METHODS", line)
    refute Contracts::Capybara.forwards?("module Capybara\n  module DSL\n    def self.x\n#{dsl.lines[2..8].join}    end\n  end\nend\n",
      "Capybara::DSL", "Session::DSL_METHODS", line)
  end

  def test_a_helper_without_the_include_adds_nothing
    files = { "test/test_helper.rb" => "class ActionDispatch::IntegrationTest\nend\n" }
    assert_equal [BEFORE, { unresolved: "the test helper does not include Capybara::DSL" }],
      written("capybara", text: BEFORE, files:, sources: SOURCES, seen:)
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
    assert_raises(RuntimeError) { written("capybara", text: BEFORE, files: HELPER, sources: SOURCES, seen: seen(returns:)) }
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

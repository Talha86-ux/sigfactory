# frozen_string_literal: true

# Only the gem writes the names. The evidence checks both ways of
# declaring them without needing a spec from an application.
require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "custom_matchers"

class CustomMatchersContractTest < Minitest::Test
  include Contracts::ContractCase

  def test_both_matchers_must_work
    sources = { "lib/rspec/matchers/dsl.rb" => { gem: "rspec-expectations-0.0.0", sha256: "f" * 64 } }
    sources["lib/rspec/matchers.rb"] = sources.fetch("lib/rspec/matchers/dsl.rb")
    before = "class ::Parcel\nend\n"
    text, = written("custom_matchers", text: before, sources: sources, seen: { positive: true, negative: true })
    assert_equal before, text
    assert_raises(RuntimeError) { written("custom_matchers", text: before, sources: sources, seen: { positive: true, negative: false }) }
  end
end

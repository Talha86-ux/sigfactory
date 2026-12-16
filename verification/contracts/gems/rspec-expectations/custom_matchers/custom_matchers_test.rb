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
    sources["lib/rspec/support/with_keywords_when_needed.rb"] = { gem: "rspec-support-0.0.0", sha256: "a" * 64 }
    before = "class ::Parcel\nend\n"
    text, = written("custom_matchers", text: before, sources: sources, seen: { positive: true, negative: true, receivers: true })
    assert_equal before, text
    assert_raises(RuntimeError) { written("custom_matchers", text: before, sources: sources, seen: { positive: true, negative: true, receivers: false }) }
  end
end

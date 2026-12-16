# frozen_string_literal: true

# A custom matcher must be declared on the matcher module itself.
# Reading a name never evaluates the argument or its block.
require "test_helper"
require "hegel"
require "sigfactory/outline"

class CustomMatchersTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_only_a_top_level_declaration_supplies_a_literal_name
    Hegel.test(test_cases: 50, seed: 17) do |tc|
      owner = tc.draw(sampled_from(%w[RSpec::Matchers ::RSpec::Matchers Shop::Matchers]))
      name = tc.draw(sampled_from([':cost_coins', '"cost_coins"', 'choice']))
      suffix = tc.draw(sampled_from(["", " if enabled"]))
      negated = tc.draw(sampled_from([true, false]))
      call = negated ? "define_negated_matcher(#{name}, :cost)" : "define(#{name}) { raise }"
      source = negated ? "negated_matchers" : "custom_matchers"
      expected = owner == "Shop::Matchers" || !suffix.empty? ? [] : [[source, name == "choice" ? nil : "cost_coins", 1]]
      assert_equal expected, Sigfactory::Outline.custom_matchers("#{owner}.#{call}#{suffix}")
    end
  end
end

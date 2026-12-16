# frozen_string_literal: true

# A matcher note changes the owner of a def. No other Ruby text moves,
# and a declaration without a checked class gets no note.
require "test_helper"
require "hegel"
require "sigfactory/implements"

class MatcherOwnerTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_only_a_literal_with_checked_helpers_gets_a_class
    Hegel.test(test_cases: 48, seed: 23) do |tc|
      path = tc.draw(sampled_from(%w[spec/order_spec.rb spec/price_spec.rb]))
      name = tc.draw(sampled_from(%w[:cost_coins computed]))
      helper = tc.draw(sampled_from(["def price = 1", "def self.price = 1", "def matches? = true"]))
      macro = tc.draw(sampled_from(%w[match failure_message other]))
      text = <<~SPEC
        RSpec::Matchers.define #{name} do |amount|
          #{helper}
          #{macro} { price == amount }
        end
      SPEC
      owner = "Sigfactory::Matcher#{Digest::SHA256.hexdigest(path)}L1"
      allowed = name == ":cost_coins" && helper == "def price = 1" && macro != "other"
      expected = allowed ? text.sub("|amount|", "|amount| # @implements ::#{owner}") : text
      assert_equal expected, Sigfactory::Implements.annotate(text, ->(key) { key == owner }, ->(_) {}, ->(_) {}, path)
      assert_equal text, Sigfactory::Implements.annotate(text, ->(_) { false }, ->(_) {}, ->(_) {}, path)
    end
  end
end

# frozen_string_literal: true

# Declare both kinds on a module in the shop process alone. Only these
# local declarations run, with a value this check makes.
require_relative "../../../conformance"

Contracts::Conformance.run("custom_matchers", plan: :required) do |check|
  require "rspec/expectations"
  host = Object.new.extend(RSpec::Matchers)
  check.observing do
    RSpec::Matchers.define :cost_coins do |count|
      match { |amount| amount == count }
    end
    RSpec::Matchers.define_negated_matcher :avoid_price, :cost_coins
  end
  check.saw(positive: host.cost_coins(3).matches?(3), negative: host.avoid_price(3).matches?(4))
end

# frozen_string_literal: true

# Declare both kinds on a module in the shop process alone. Only these
# local declarations run, with a value this check makes.
require_relative "../../../conformance"

Contracts::Conformance.run("custom_matchers", plan: :required) do |check|
  require "rspec/expectations"
  host = Object.new.extend(RSpec::Matchers)
  receivers = []
  check.observing do
    RSpec::Matchers.define :cost_coins do |count|
      receivers << self
      def coin_count(amount)
        amount
      end
      match do |amount|
        receivers << self
        coin_count(amount) == count
      end
      failure_message do
        receivers << self
        "wrong price"
      end
    end
    RSpec::Matchers.define_negated_matcher :avoid_price, :cost_coins
  end
  matcher = host.cost_coins(3)
  positive = matcher.matches?(3)
  matcher.failure_message
  own = matcher.singleton_class
  parent = matcher.method(:matches?).super_method
  same = receivers == [own, matcher, matcher] && parent &&
    parent.owner.equal?(matcher.method(:failure_message).super_method&.owner) &&
    matcher.method(:coin_count).owner.equal?(own) && !host.respond_to?(:coin_count)
  check.saw(positive: positive, negative: host.avoid_price(3).matches?(4), receivers: !!same)
end

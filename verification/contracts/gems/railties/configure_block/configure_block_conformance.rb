# frozen_string_literal: true

# Exercise the locked Railtie on our own receiver. No application boots.
require_relative "../../../conformance"

Contracts::Conformance.run("configure_block", on: :archives, dependencies_of: %w[railties]) do |check|
  require "rails"
  shop = Class.new(Rails::Railtie).instance
  check.observing do
    calls = []
    shop.configure { |argument| calls << [self, argument] }
    check.saw(receiver: calls.first&.first.equal?(shop), argument: calls.first&.last.equal?(shop), once: calls.one?)
  end
end

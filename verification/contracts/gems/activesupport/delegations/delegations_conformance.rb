# frozen_string_literal: true

# Calls delegates of each kind on objects of its own on the booted
# application, and hands the contract whether each gave what the method
# it calls gave.

require_relative "../../../conformance"

Contracts::Conformance.run("delegations", plan: :required) do |check|
  require "active_support"
  require "active_support/core_ext/module/delegation"

  target = Class.new do
    attr_reader :calls

    def initialize = (@calls = 0)
    def label = (@calls += 1; @label ||= Object.new)
    def mix(first, second = nil, key:) = yield([first, second, key])
  end
  holder = Class.new do
    attr_accessor :part

    def initialize(part) = (@part = part)
    delegate :label, :mix, to: :part
    delegate :label, to: :@part, prefix: :held
    delegate :label, to: :part, prefix: :maybe, allow_nil: true
    delegate :to_s, to: :part, prefix: :text, allow_nil: true
    delegate :inspect, to: :part, prefix: :shown
  end
  same = check.observing do
    part = target.new
    full = holder.new(part)
    empty = holder.new(nil)
    first = full.label
    {
      "to a method" => first.equal?(part.label),
      "to an instance variable" => full.held_label.equal?(part.label),
      "arguments and a block" => full.mix(:a, key: :k) { _1 } == [:a, nil, :k],
      "a prefix" => full.maybe_label.equal?(part.label),
      "allow_nil with a nil target gives nil" => empty.maybe_label.nil?,
      "a nil target without allow_nil raises" => begin
        empty.label
        false
      rescue ActiveSupport::DelegationError
        true
      end,
      "a nil target answers a name nil has" => empty.text_to_s == "" && empty.shown_inspect == "nil",
      "the target is called once" => (before = part.calls; full.label; part.calls == before + 1)
    }
  end
  check.holds("a delegate is a public method of the class it is written in") { holder.public_method_defined?(:label, false) }
  check.saw(same:)
end

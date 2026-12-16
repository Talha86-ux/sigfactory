# frozen_string_literal: true

# Calls the class methods of a subclass of ActiveSupport::CurrentAttributes
# of its own on the booted application, and hands the contract whether
# each gave what the instance method of the name gave.

require_relative "../../../conformance"

Contracts::Conformance.run("current_attributes", plan: :required) do |check|
  require "active_support"
  require "active_support/current_attributes"

  # Rails keys a subclass's instance by the class's name, so the classes
  # get names before their bodies run.
  mixin = Module.new do
    def mixed = (@mixed ||= Object.new)
  end
  current = Class.new(ActiveSupport::CurrentAttributes)
  Contracts.const_set(:ConformanceCurrent, current)
  current.class_eval do
    include mixin

    def calls = (@calls ||= 0)
    def made = (@calls = calls + 1; @made ||= Object.new)
    def mix(first, second = nil, key:) = yield([first, second, key])
  end
  child = Class.new(current)
  Contracts.const_set(:ConformanceCurrentChild, child)
  same = check.observing do
    ActiveSupport::CurrentAttributes.clear_all
    {
      "a def" => current.made.equal?(current.instance.made),
      "arguments and a block" => current.mix(:a, key: :k) { _1 } == [:a, nil, :k],
      "a method of an included module" => current.mixed.equal?(current.instance.mixed),
      "the instance method is called once" => (before = current.instance.calls; current.made; current.instance.calls == before + 1),
      "one instance for the class" => current.instance.equal?(current.instance) && current.instance.instance_of?(current),
      "a subclass has its own instance" => child.instance.instance_of?(child) && !child.made.equal?(current.made)
    }
  ensure
    ActiveSupport::CurrentAttributes.clear_all
  end
  check.holds("a def's class method is a public method of the class") { current.singleton_class.public_method_defined?(:made, false) }
  check.saw(same:)
end

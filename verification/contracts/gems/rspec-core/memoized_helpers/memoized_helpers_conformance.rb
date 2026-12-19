# frozen_string_literal: true

# Defines each kind of memoized helper on a made-up example group, calls
# the methods on an instance of the group, and hands the contract whether
# each gave the very object its block gave. No spec file is read and no
# example runs.

require_relative "../../../conformance"

Contracts::Conformance.run("memoized_helpers", on: :archives, dependencies_of: %w[rspec-core]) do |check|
  require "rspec/core"

  # Objects of their own, so equal? says the method returned the block's
  # value and not a copy.
  value = Object.new
  other = Object.new
  outer = nil
  inner = nil
  check.observing do
    outer = RSpec.describe("parcel") do
      let(:plain) { value }
      let(:fresh) { Object.new }
      let(:with_example) { |example| [example, value] }
      let!(:eager) { value }
      subject(:named) { value }
      let(:twice) { other }
      let(:twice) { value }
    end
    inner = outer.describe("nested") { let(:plain) { other } }
  end
  bare = RSpec.describe("bare") do
    subject { value }
  end
  eager = RSpec.describe("eager") do
    subject! { value }
  end
  check.holds("let defines the method on the group itself") { outer.instance_method(:plain).owner.equal?(outer) }
  same = check.observing do
    group = outer.new
    fresh = group.fresh
    {
      "let" => group.plain.equal?(value),
      "let, called again" => group.fresh.equal?(fresh),
      "let with the example as the block's argument" => group.with_example.last.equal?(value),
      "let!" => group.eager.equal?(value),
      "subject" => bare.new.subject.equal?(value),
      "a named subject" => group.named.equal?(value),
      "subject under a named subject" => group.subject.equal?(value),
      "subject!" => eager.new.subject.equal?(value),
      "a nested group's let of the same name" => inner.new.plain.equal?(other),
      "the outer group's let beside it" => outer.new.plain.equal?(value),
      "a later let of the same name" => group.twice.equal?(value),
      "let when the configuration is not threadsafe" => begin
        RSpec.configuration.threadsafe = false
        unsafe = outer.new
        unsafe.plain.equal?(value) && unsafe.fresh.equal?(unsafe.fresh)
      ensure
        RSpec.configuration.threadsafe = true
      end
    }
  end
  check.saw(same:)
end

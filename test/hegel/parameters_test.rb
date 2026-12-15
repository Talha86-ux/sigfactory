# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/parameters"

# Calls drawn from a few argument types as Steep prints them, some of them
# unions, some untyped: a parameter's type does not depend on the order of
# the calls, it holds what every call passed, it has nil only when a call
# passed nil, and one more call with an untyped argument, or one the
# checker could not resolve, leaves it untyped.
class ParametersPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  P = Sigfactory::Parameters

  SETTINGS = { test_cases: 200, seed: 29 }.freeze

  TYPES = ["::Integer", "::String", "nil", "::String | nil", "::Array[::Integer]", "(::Integer | ::Float)", "bool", "::Symbol"].freeze

  METHOD = P::Method.new(owner: "::Crate", name: "pack", parameters: [Sigfactory::Facts::Parameter.new(kind: "req", name: "item")],
                         callers: ["::Crate"], open: nil)

  def call(type, line) = P::Call.new(path: "app/models/crate.rb", line: line, name: "pack", kind: "typed", receiver: nil, receiver_type: nil,
                                     reached: ["::Crate#pack"], arguments: [["lvar", type]], keywords: {}, spread: nil)

  def decision(calls) = P.decide([METHOD], calls, []).fetch(0)

  def drawn(tc) = tc.draw(arrays(sampled_from(TYPES), min_size: 1, max_size: 5)).each_with_index.map { |type, index| call(type, index + 2) }

  def test_the_type_does_not_depend_on_the_order_of_the_calls
    Hegel.test(**SETTINGS) do |tc|
      calls = drawn(tc)
      turn = tc.draw(integers(min_value: 0, max_value: 4))
      assert_equal decision(calls).type, decision(calls.rotate(turn).reverse).type
    end
  end

  def test_the_type_holds_every_passed_type_and_nil_only_when_passed
    Hegel.test(**SETTINGS) do |tc|
      calls = drawn(tc)
      type = decision(calls).type
      refute_nil type
      arms = Sigfactory::Results.arms(type)
      calls.each { |found| Sigfactory::Results.arms(found.arguments.fetch(0).last).each { assert_includes arms, _1 } }
      assert_equal calls.any? { Sigfactory::Results.arms(_1.arguments.fetch(0).last).include?("nil") }, arms.include?("nil")
    end
  end

  def test_one_untyped_or_unresolved_call_leaves_it_untyped
    Hegel.test(**SETTINGS) do |tc|
      calls = drawn(tc)
      extra = tc.draw(booleans) ? call("untyped", 40) : call("::Integer", 40).with(kind: "untyped", reached: [])
      at = tc.draw(integers(min_value: 0, max_value: calls.size))
      found = decision(calls.insert(at, extra))
      assert_nil found.type
      assert_includes found.reason, "app/models/crate.rb:40"
    end
  end
end

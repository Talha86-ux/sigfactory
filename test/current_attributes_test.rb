# frozen_string_literal: true

require "test_helper"
require "sigfactory/current_attributes"

# The research rule on made-up calls: an attribute's reader gives what
# every write of it passes, with nil, and stays untyped where a write may
# come in that the checker does not show.
class CurrentAttributesTest < Minitest::Test
  C = Sigfactory::CurrentAttributes
  P = Sigfactory::Parameters

  def call(name, type, reached:, kind: "typed", receiver: "const", line: 3)
    P::Call.new(path: "app/controllers/sessions_controller.rb", line:, name:, kind:, receiver:, receiver_type: "singleton(::Current)",
                reached:, arguments: [["lvar", type]], keywords: {}, spread: nil)
  end

  def attribute(open: nil) = C::Attribute.new(owner: "::Current", name: "shopper", open:)

  def decide(calls, names = [], attribute: self.attribute) = C.decide([attribute], calls, names, {}).map { [_1.singleton, _1.type, _1.reason] }

  def test_the_reader_gives_every_write_with_nil
    calls = [call("shopper=", "::Customer", reached: ["::Current.shopper="]), call("shopper=", "::Admin", reached: ["::Current#shopper="], receiver: "self")]
    assert_equal [[false, "::Admin | ::Customer | nil", nil], [true, "::Admin | ::Customer | nil", nil]], decide(calls)
  end

  def test_a_way_in_the_checker_does_not_show_keeps_it_untyped
    typed = call("shopper=", "::Customer", reached: ["::Current.shopper="])
    assert_includes decide([typed, call("shopper=", "untyped", reached: [], kind: "untyped", line: 9)]).first.last, "could not resolve the call"
    assert_includes decide([typed, call("set", "::Hash[::Symbol, ::Customer]", reached: ["::Current.set"])]).first.last, "by key"
    assert_includes decide([call("shopper=", "untyped", reached: ["::Current.shopper="])]).first.last, "is untyped"
    named = P::Name.new(path: "lib/tasks/seed.rake", line: 2, owner: nil, name: "shopper=", how: "symbol", passes: nil)
    assert_includes decide([typed], [named]).first.last, "something may write it by that name"
    assert_includes decide([typed], attribute: attribute(open: "Current defines shopper= itself")).first.last, "defines shopper= itself"
    assert_includes decide([]).first.last, "no call the checker read writes shopper"
    # A send by a name that is a value, on any receiver, may write it only
    # with one argument: with none, the writer raises before it writes.
    sent = ->(arguments) { P::Call.new(path: "app/models/shelf.rb", line: 4, name: "send", kind: "untyped", receiver: "lvar", receiver_type: nil, reached: [], arguments:, keywords: {}, spread: nil) }
    assert_nil decide([typed, sent.([["lvar", "untyped"]])]).first.last
    assert_includes decide([typed, sent.([["lvar", "untyped"], ["lvar", "::Customer"]])]).first.last, "names its method at run time"
  end
end

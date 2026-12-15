# frozen_string_literal: true

# Holds the body call reader to the shapes it names: a call of a name on
# self with no block, the one statement of a body, and the literal keywords
# of a call's one hash; and to the shapes it refuses: a receiver, a block,
# safe navigation, two statements, a key that is no plain name, a key said
# twice, and arguments that are not one hash.

require "minitest/autorun"
require "prism"
require_relative "body_calls"

class BodyCallsTest < Minitest::Test
  def call(text) = Prism.parse(text).value.statements.body.first

  def test_an_implicit_call_has_no_receiver_and_no_block
    assert BodyCalls.implicit_call?(call("order(created_at: :desc)"), :order)
    refute BodyCalls.implicit_call?(call("order(created_at: :desc)"), :where)
    refute BodyCalls.implicit_call?(call("self.order(created_at: :desc)"), :order)
    refute BodyCalls.implicit_call?(call("order { 1 }"), :order)
    refute BodyCalls.implicit_call?(call("x&.order"), :order)
  end

  def test_single_gives_the_one_statement
    assert_equal "a", BodyCalls.single(Prism.parse("a").value.statements).slice
    assert_nil BodyCalls.single(Prism.parse("a\nb").value.statements)
    assert_nil BodyCalls.single(nil)
  end

  def test_keywords_of_one_hash
    keywords = BodyCalls.keywords(call("order(created_at: :desc, id: :asc)"))
    assert_equal %w[created_at id], keywords.keys
    assert_equal ":desc", keywords.fetch("created_at").slice
    ["order(Created: :desc)", "order(a: 1, a: 2)", "order(:a)", "order({ a: 1 }, b: 2)", "order", "order(\"a\" => 1)"].each do |text|
      assert_nil BodyCalls.keywords(call(text)), text
    end
  end
end

# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/signatures"

# Answers of a checker drawn from a few types as Steep prints them, some
# of them unions, some untyped, some that mean another type in each
# class: the union does not depend on the order of the returns, a
# decision never has a type that is untyped or such a word as a whole,
# an untyped return always leaves the method untyped, and Signatures
# writes nothing new for a decision that gives no type.
class ResultsPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  R = Sigfactory::Results

  SETTINGS = { test_cases: 200, seed: 23 }.freeze

  TYPES = ["::Integer", "::String", "nil", "::String | nil", "::Array[untyped]", "(::Integer | ::Float)", "^(::Integer) -> ::String | nil",
           "::Hash[::Symbol, ::Integer | nil]", "untyped", "::Integer | untyped", "self", "bot", "void", "bool", "\"a|b\""].freeze

  METHOD = R::Method.new(owner: "::Crate", name: "pack", singleton: false, overloaded: false, declared: false, family: [], library: nil)

def result(body, returns, built: false) = R::Result.new(path: "app/models/crate.rb", line: 2, owner: "::Crate", name: "pack", singleton: false, body: body, body_text: nil, returns: returns, built: built)

def decision(body, returns, built: false) = R.decide([METHOD], [result(body, returns, built: built)]).fetch(0)

# A hash the code builds with its keys written out loses its type exactly
# when the union holds a hash keyed by Symbol at the top, and otherwise
# decides as a value no literal built.
def test_a_built_hash_is_untyped_exactly_when_an_arm_is_keyed_by_symbol
  Hegel.test(**SETTINGS) do |tc|
    body = tc.draw(sampled_from(TYPES))
    returns = tc.draw(arrays(sampled_from(TYPES), max_size: 3))
    plain = decision(body, returns)
    built = decision(body, returns, built: true)
    if plain.type && R.arms(plain.type).any? { _1.start_with?("::Hash[::Symbol,") }
      assert_nil built.type
      assert_includes built.reason, R::KEYS_LOST
    else
      assert_equal [plain.type, plain.reason], [built.type, built.reason]
    end
  end
end

  def test_the_union_does_not_depend_on_the_order_of_the_returns
    Hegel.test(**SETTINGS) do |tc|
      body = tc.draw(sampled_from(TYPES))
      returns = tc.draw(arrays(sampled_from(TYPES), max_size: 4))
      turn = tc.draw(integers(min_value: 0, max_value: 4))
      assert_equal [decision(body, returns).type], [decision(body, returns.rotate(turn).reverse).type]
      assert_equal R.union([body, *returns]), R.union([body, *returns].rotate(turn).reverse)
    end
  end

  def test_a_decision_never_has_a_type_that_is_unwritten_as_a_whole
    Hegel.test(**SETTINGS) do |tc|
      found = decision(tc.draw(sampled_from(TYPES)), tc.draw(arrays(sampled_from(TYPES), max_size: 4)))
      assert (found.type.nil? ^ found.reason.nil?), found.inspect
      next unless found.type

      R.arms(found.type).each { refute_includes R::UNWRITTEN, _1, found.type }
    end
  end

  def test_an_untyped_return_always_leaves_the_method_untyped
    Hegel.test(**SETTINGS) do |tc|
      body = tc.draw(sampled_from(TYPES))
      returns = tc.draw(arrays(sampled_from(TYPES), max_size: 3))
      at = tc.draw(integers(min_value: 0, max_value: returns.size))
      assert_nil decision(body, returns.insert(at, "untyped")).type
    end
  end

  def test_a_variable_has_nil_unless_initialize_writes_it_or_its_reads_are_settled
    Hegel.test(**SETTINGS) do |tc|
      settled = tc.draw(booleans)
      writes = tc.draw(arrays(sampled_from(%w[initialize ship rename]), min_size: 1, max_size: 4)).each_with_index.map do |within, line|
        R::Assignment.new(path: "app/models/crate.rb", line: line, owner: "::Crate", name: "@lid", type: "::Integer", within: within, singleton: false)
      end
      type = R.variables(writes, settled: settled ? [["::Crate", "@lid"]] : [["::Crate", "@cap"]]).fetch(0).type
      assert_equal settled || writes.any? { _1.within == "initialize" } ? "::Integer" : "::Integer | nil", type
    end
  end

  def plain = @plain ||= Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines)

  # Each case writes the shop's signatures once, which takes half a second.
  def test_decisions_that_give_no_type_write_what_the_skeletons_write_today
    owners = Shop.facts.namespaces.map { "::#{_1.name}" }.first(40) + ["::Nowhere"]
    Hegel.test(test_cases: 20, seed: 29) do |tc|
      methods = tc.draw(arrays(sampled_from(owners), max_size: 6)).map do |owner|
        R::Decision.new(owner: owner, name: tc.draw(sampled_from(%w[heading subscribed call label])), singleton: tc.draw(booleans), type: nil, reason: "a reason")
      end
      variables = tc.draw(arrays(sampled_from(owners), max_size: 3)).map { R::Variable.new(owner: _1, name: "@lid", type: nil, reason: "a reason") }
      written = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines, [], R::Decisions.new(methods: methods.uniq, variables: variables.uniq, parameters: []))
      assert_equal plain, written
    end
  end
end

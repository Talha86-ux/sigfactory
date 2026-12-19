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
  # Assignment returns the argument. A call through send can see the
  # body result, so the method itself follows the same rule as any def.
  def test_a_writer_gets_its_body_result
    Hegel.test(**SETTINGS) do |tc|
      body = tc.draw(sampled_from(TYPES))
      returns = tc.draw(arrays(sampled_from(TYPES), max_size: 3))
      name = tc.draw(sampled_from(["label=", "[]="]))
      plain = decision(body, returns)
      writer = R.decide([METHOD.with(name:)], [result(body, returns).with(name:)]).fetch(0)
      assert_equal [plain.type, plain.reason], [writer.type, writer.reason]
    end
  end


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

  # An override of a library's method takes its body's type exactly where
  # the declared result of every overload holds it: with the body's own
  # arms declared, it takes the plain decision; with untyped declared, too;
  # and a declared result that leaves out one of the decision's arms keeps
  # it untyped.
  def test_an_override_takes_its_body_where_every_declared_result_holds_it
    plain_arms = ["::Integer", "::String", "nil", "::Array[untyped]", "bool"]
    Hegel.test(**SETTINGS) do |tc|
      body = tc.draw(sampled_from(TYPES))
      returns = tc.draw(arrays(sampled_from(TYPES), max_size: 3))
      plain = decision(body, returns)
      library = METHOD.with(library: "Object")
      held = ->(bounds) { R.decide([library.with(bounds:)], [result(body, returns)]).fetch(0) }
      if plain.type.nil?
        assert_nil held.([["untyped"]]).type
        next
      end

      own = R.arms(plain.type)
      assert_equal plain.type, held.([own]).type
      assert_equal plain.type, held.([["untyped"], own]).type
      missing = own.find { plain_arms.include?(_1) }
      next unless missing

      decided = held.([own - [missing]])
      assert_nil decided.type
      assert_includes decided.reason, "does not hold for every overload"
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

  def test_naming_an_unknown_write_input_never_changes_a_variable_type
    Hegel.test(**SETTINGS) do |tc|
      writes = tc.draw(arrays(sampled_from(TYPES), min_size: 1, max_size: 4)).each_with_index.map do |type, line|
        R::Assignment.new(path: "lib/crate.rb", line: line + 1, owner: "::Crate", name: "@lid", type: type, within: "pack", singleton: false)
      end
      named = writes.map { _1.type == "untyped" ? _1.with(input: "item") : _1 }
      assert_equal R.variables(writes).map(&:type), R.variables(named).map(&:type)
    end
  end

  def test_a_variable_has_nil_unless_its_reads_are_settled
    Hegel.test(**SETTINGS) do |tc|
      settled = tc.draw(booleans)
      writes = tc.draw(arrays(sampled_from(%w[initialize ship rename]), min_size: 1, max_size: 4)).each_with_index.map do |within, line|
        R::Assignment.new(path: "app/models/crate.rb", line: line, owner: "::Crate", name: "@lid", type: "::Integer", within: within, singleton: false)
      end
      type = R.variables(writes, settled: settled ? [["::Crate", "@lid"]] : [["::Crate", "@cap"]]).fetch(0).type
      external = R.variables(writes, attributes: [["::Crate", "@lid"]]).fetch(0)
      assert_nil external.type
      assert_includes external.reason, "attribute writer"
      assert_equal settled ? "::Integer" : "::Integer | nil", type
    end
  end

  # A checker that types a write whose value reads the variable from the
  # variable's declaration: untyped while it has none, else the declared
  # type kept, widened, or lost. The rounds settle within four, and the
  # variable gets the union of all its writes, or stays untyped when one
  # of them is.
  def test_writes_that_read_the_variable_settle_at_the_union_of_all_writes
    Hegel.test(**SETTINGS) do |tc|
      others = tc.draw(arrays(sampled_from(["::Integer", "::String", "untyped"]), min_size: 1, max_size: 3))
      selves = tc.draw(arrays(sampled_from([:keep, :widen, :lose]), min_size: 1, max_size: 2))
      itself = selves.each_index.map { ["app/models/crate.rb", 10 + _1, "@lid", "@lid"] }
      before = [] #: Array[Sigfactory::Results::Variable]
      rounds = 0
      loop do
        declared = before.fetch(0, nil)&.type
        writes = others.each_with_index.map { |type, line| R::Assignment.new(path: "app/models/crate.rb", line: line, owner: "::Crate", name: "@lid", type: type, within: "ship", singleton: false) }
        writes += selves.each_with_index.map do |self_write, at|
          type = if declared.nil? || self_write == :lose then "untyped"
                 elsif self_write == :widen then R.union([declared, "::Symbol"])
                 else declared
                 end
          R::Assignment.new(path: "app/models/crate.rb", line: 10 + at, owner: "::Crate", name: "@lid", type: type, within: "ship", singleton: false)
        end
        found = R.variables(writes, reads: itself, before: before)
        rounds += 1
        assert_operator rounds, :<=, 4, [others, selves].inspect
        break if found == before

        before = found
      end
      expected = if others.include?("untyped") || selves.include?(:lose) then nil
                 else R.union(others + (selves.include?(:widen) ? ["::Symbol"] : []) + ["nil"])
                 end
      assert_equal [expected], before.map(&:type), [others, selves].inspect
    end
  end

  # Two variables in a cycle: @lid has writes from outside, @cap is only
  # written from @lid, and @lid is written back from @cap. A checker
  # types a read from the variable's declaration. The rounds settle at
  # the union of @lid's writes from outside for both, or leave both
  # untyped when any write is untyped, and never at a bottom.
  def test_a_cycle_of_two_variables_settles_at_what_comes_in_from_outside
    Hegel.test(**SETTINGS) do |tc|
      others = tc.draw(arrays(sampled_from(["::Integer", "::String", "untyped"]), min_size: 0, max_size: 3))
      copy = tc.draw(sampled_from([:keep, :lose]))
      back = tc.draw(sampled_from([:keep, :lose]))
      reads = [["app/models/crate.rb", 20, "@cap", "@lid"], ["app/models/crate.rb", 21, "@lid", "@cap"]]
      before = [] #: Array[Sigfactory::Results::Variable]
      rounds = 0
      loop do
        declared = ->(name) { before.find { _1.name == name }&.type }
        read = ->(name, how) { declared.(name).nil? || how == :lose ? "untyped" : declared.(name).to_s }
        writes = others.each_with_index.map { |type, line| R::Assignment.new(path: "app/models/crate.rb", line: line, owner: "::Crate", name: "@lid", type: type, within: "ship", singleton: false) }
        writes << R::Assignment.new(path: "app/models/crate.rb", line: 20, owner: "::Crate", name: "@cap", type: read.("@lid", copy), within: "ship", singleton: false)
        writes << R::Assignment.new(path: "app/models/crate.rb", line: 21, owner: "::Crate", name: "@lid", type: read.("@cap", back), within: "ship", singleton: false)
        found = R.variables(writes, reads: reads, before: before)
        rounds += 1
        assert_operator rounds, :<=, 5, [others, copy, back].inspect
        break if found == before

        before = found
      end
      expected = if others.empty? || others.include?("untyped") || [copy, back].include?(:lose) then nil
                 else R.union(others + ["nil"])
                 end
      assert_equal [expected, expected], before.map(&:type), [others, copy, back].inspect
      assert(before.all? { _1.type || _1.reason }, before.inspect)
    end
  end

  def plain = @plain ||= Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines)

  # Each case writes the shop's signatures once, which takes half a second.
  def test_decisions_that_give_no_type_write_what_the_skeletons_write_today
    owners = Shop.facts.namespaces.map { "::#{_1.name}" }.first(40) + ["::Nowhere"]
    Hegel.test(test_cases: 20, seed: 29) do |tc|
      methods = tc.draw(arrays(sampled_from(owners), max_size: 6)).map do |owner|
        R::Decision.new(owner: owner, name: tc.draw(sampled_from(%w[heading subscribed call label])), singleton: tc.draw(booleans), type: nil, reason: "a reason", pure: false)
      end
      variables = tc.draw(arrays(sampled_from(owners), max_size: 3)).map { R::Variable.new(owner: _1, name: "@lid", type: nil, reason: "a reason") }
      written = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines, [], R::Decisions.new(methods: methods.uniq, variables: variables.uniq, parameters: []))
      assert_equal plain, written
    end
  end

  def test_the_order_of_other_writes_cannot_choose_a_controller_for_a_shared_callback
    owners = %w[::BoxesController ::OrdersController]
    callbacks = owners.map do |owner|
      Sigfactory::Assigned::Concern.new(owner:, name: "@item", source: "::Items", method_name: "load_item",
                                       path: "items.rb", line: 3, reason: nil)
    end
    write = R::Assignment.new(owner: "::Items", path: "items.rb", line: 3, name: "@item", type: "untyped",
                              within: "load_item", singleton: false, input: "current_customer")
    Hegel.test(test_cases: 25, seed: 45) do |tc|
      other = write.with(owner: tc.draw(sampled_from(["::Shop", nil])), path: "a.rb", line: tc.draw(integers(min_value: 1, max_value: 40)))
      rows = owners.map { |owner| R::Variable.new(owner:, name: "@item", type: nil, reason: R.write_reason(other)) }
      expected = rows.map { _1.with(reason: R.write_reason(write)) }
      [write, other].permutation.each do |writes|
        assert_equal expected, R.explain_concerns(rows, writes, callbacks)
      end
    end
  end
end

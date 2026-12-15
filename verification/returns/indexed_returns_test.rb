# frozen_string_literal: true

require "minitest/autorun"
require_relative "readers"
require_relative "../pipeline/chain"
require_relative "indexed_certificates"

class IndexedReturnsTest < Minitest::Test
  def evidence(body)
    Readers.find(Prism.parse("class Pick; #{body}; end").value)[["Pick", true, "value"]]
  end

  def test_argument_alias_and_negative_index
    fact = evidence("def self.value(ignored, items); copy = items; result = copy[-1]; result; end")
    assert_equal [1, -1], fact.fetch(:indexed).values_at(:slot, :index)
    assert_equal "[A] (top, ::Array[A]) -> A?", IndexedReturns.function(1, 2)
    assert_nil evidence("def self.value(items, other); result = items[0]; unused = other[0]; result; end")
    assert_nil evidence("def self.value(items); cell = items[0]; cell[0]; end")
    assert_nil evidence("def self.value(items, index) = items[index]")
    assert_nil evidence("def self.value(items) = items[0, 1]")
  end

  def test_out_of_bounds_and_subclass_override
    body = "def self.value(items); alias_items = items; alias_items[-1]; end"
    scope = Module.new
    scope.module_eval("class Pick; #{body}; end")
    pick = scope.const_get(:Pick)
    element = Object.new
    assert_nil pick.value([])
    assert_same element, pick.value([:first, element])
    assert_equal false, pick.value([false])
    override = Class.new(Array) { def [](_index) = :replacement }
    assert_equal :replacement, pick.value(override.new)
  end

  def test_two_lookup_results_keep_independent_nil_values
    body = "def self.value(items); first = items[0]; tail = items[-2]; result = [first, tail]; result; end"
    fact = evidence(body)
    assert_equal [0, -2], fact.fetch(:indexed).fetch(:indices)
    assert_equal "[A?, A?]", fact.fetch(:type)
    assert_nil evidence("def self.value(first, second) = [first[0], second[0]]")
    assert_nil evidence("def self.value(items) = [items[0], :tag]")

    scope = Module.new
    scope.module_eval("class Pick; #{body}; end")
    pick = scope.const_get(:Pick)
    assert_equal [nil, nil], pick.value([])
    assert_equal [:present, nil], pick.value([:present])
    assert_equal [:first, :second], pick.value([:first, :second, :third])

    signature = Readers.signature({ owner: "Pick", kind: "class", singleton: true, name: "value", evidence: fact })
    fn = RBS::Parser.parse_signature(signature).last.first.members.first.overloads.first.method_type
    assert_equal [1, 0, 2], IndexedCertificates.extract(fn)
    source = "class Probe\n def read(items) = Pick.value(items)\n def wrong(items) = Pick.value(items)\nend"
    types = "class Probe\n def read: (Array[Integer]) -> [Integer?, Integer?]\n def wrong: (Array[Integer]) -> [Integer, Integer?]\nend"
    errors = Pipeline::Chain.measure({ "app/probe.rb" => source }, signature + types)[:diagnostics]
    assert_equal [[3, "Ruby::MethodBodyTypeMismatch"]], errors.map { _1.values_at(:line, :id) }
  end

  def test_steep_checks_the_optional_result
    body = "def self.value(items) = items[2]"
    fact = evidence(body)
    signature = Readers.signature({ owner: "Pick", kind: "class", singleton: true, name: "value", evidence: fact })
    fn = RBS::Parser.parse_signature(signature).last.first.members.first.overloads.first.method_type
    assert_equal [1, 0], IndexedCertificates.extract(fn)

    source = "class Probe\n def read(items) = Pick.value(items)\n def wrong(items) = Pick.value(items)\nend"
    types = "class Probe\n def read: (Array[Integer]) -> Integer?\n def wrong: (Array[Integer]) -> Integer\nend"
    diagnostics = Pipeline::Chain.measure({ "app/probe.rb" => source }, signature + types)[:diagnostics]
    assert_equal [[3, "Ruby::MethodBodyTypeMismatch"]], diagnostics.map { _1.values_at(:line, :id) }
  end
end

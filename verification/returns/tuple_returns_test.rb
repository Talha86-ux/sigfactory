# frozen_string_literal: true

require "minitest/autorun"
require_relative "readers"
require_relative "dependency_tuple_certificates"
require_relative "../pipeline/chain"

class TupleReturnsTest < Minitest::Test
  def evidence(source)
    Readers.find(Prism.parse("class LabelPair; #{source}; end").value)[["LabelPair", true, "combine"]]
  end

  def test_distinct_and_repeated_argument_slots
    fact = evidence("def self.combine(first, ignored, last) = [last, first, first, :suffix]")
    assert_equal [2, 0, 0, nil], fact[:tuple].map { _1[:slot] }
    assert_equal "[A0, A2] (A0, top, A2) -> [A2, A0, A0, ::Symbol]", TupleReturns.function(fact[:tuple], 3)
    assert_equal [1, 0], evidence("def self.combine(a, b); return b, a; end")[:tuple].map { _1[:slot] }
    assert_nil evidence("def self.combine(a); [*a]; end")
    assert_nil evidence("def self.combine(a); [a.to_s]; end")
    assert_nil evidence("def self.combine(a = fetch); [a]; end")
  end

  def test_steep_rejects_a_swapped_tuple
    body = "def self.combine(first, last) = [last, first, first]"
    fact = evidence(body)
    signature = Readers.signature({ owner: "LabelPair", kind: "class", singleton: true, name: "combine", evidence: fact })
    scope = Module.new
    scope.module_eval("class LabelPair; #{body}; end")
    a = Object.new
    b = Object.new
    result = scope.const_get(:LabelPair).combine(a, b)
    assert_same b, result[0]
    assert_same a, result[1]
    assert_same a, result[2]
    fn = RBS::Parser.parse_signature(signature).last.first.members.first.overloads.first.method_type
    assert_equal [2, [{"slot" => 1}, {"slot" => 0}, {"slot" => 0}]], DependencyTupleCertificates.extract(fn)

    calls = "class Probe\n def read = LabelPair.combine(1, 'x')\n def wrong = LabelPair.combine(1, 'x')\nend"
    types = "class Probe\n def read: () -> [String, Integer, Integer]\n def wrong: () -> [Integer, String, Integer]\nend"
    errors = Pipeline::Chain.measure({ "app/probe.rb" => calls }, signature + types)[:diagnostics]
    assert_equal [[3, "Ruby::MethodBodyTypeMismatch"]], errors.map { _1.values_at(:line, :id) }
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require_relative "readers"
require_relative "projection_certificates"

class ProjectionTest < Minitest::Test
  def infer(definition)
    tree = Prism.parse("class Example; #{definition}; end")
    assert tree.success?
    Readers.find(tree.value)[["Example", false, "choose"]]
  end

  def test_preserves_the_selected_position
    first = infer("def choose(a, b) = a")
    second = infer("def choose(a, b); return b; end")
    assert_equal %w[a b], first[:formals]
    assert_equal 0, first[:projection]
    assert_equal 1, second[:projection]
    assert_equal "[T] (top, T) -> T", Readers.function("T", second[:projection], 2)
    assert_raises(RuntimeError) { Readers.function("T", 2, 2) }
  end

  def test_unsupported_bindings_and_effects
    assert_nil infer("def choose(a, b = nil) = a")
    assert_nil infer("def choose(a, *rest) = a")
    assert_nil infer("def choose(a, b:) = a")
    assert_nil infer("def choose((a, b)) = b")
    assert_nil infer("def choose(a, &block) = a")
    assert_equal "::Integer", infer("def choose(a); a = 1; a; end")[:type]
    assert_nil infer("def choose(a) = a.to_s")
    assert_nil infer("def choose(a) = yield(a)")
  end

  def test_only_top_and_the_shared_variable_are_admitted
    ["[T] (T, T) -> T", "[T] (T) -> String", "[T] (T, ?top) -> T", "[T] (untyped, T) -> T",
     "[T < String] (T) -> T", "[T] (T) { () -> void } -> T"].each do |text|
      assert_raises(RuntimeError) { ProjectionCertificates.selection(RBS::Parser.parse_method_type(text)) }
    end
  end

  def test_a_swapped_signature_reaches_the_proof_as_a_different_slot
    key = ["example", "lib/example.rb", "Example", false, "choose"]
    runtime = { "projections" => [{ "key" => key, "arity" => 2, "slot" => 1 }] }
    report = { "emitted" => [{ "key" => key, "evidence" => { "projection" => 1 } }],
               "summary" => { "projected_returns" => 1 } }
    text = "class ::Example\n  def choose: [T] (top, T) -> T\nend\n"
    assert_equal [[0, 2, 1, 2, 1]], ProjectionCertificates.rows(runtime, report, text)
    altered = text.sub("top, T", "T, top")
    assert_equal [[0, 2, 1, 2, 0]], ProjectionCertificates.rows(runtime, report, altered)
    assert_raises(RuntimeError) { ProjectionCertificates.rows(runtime, report, text.sub("def choose", "def self.choose")) }
    assert_raises(RuntimeError) { ProjectionCertificates.render([[0, 2, 1, 2, "0"]]) }
  end
end

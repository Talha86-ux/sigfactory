# frozen_string_literal: true

# Fail closed on unsupported enum representations and mismatched coverage.
require "minitest/autorun"
require_relative "model_certificates"

class ModelTest < Minitest::Test
  def test_nil_and_exact_labels_are_required
    labels = ModelCertificates.labels(RBS::Parser.parse_type('("a" | "b")?'))
    assert_equal %w[a b], labels
    ['"a" | "b"', '("a" | :b)?', 'String?', 'untyped'].each do |type|
      assert_raises(RuntimeError) { ModelCertificates.labels(RBS::Parser.parse_type(type)) }
    end
    mapping = { "a" => "one", "b" => "two" }
    assert_includes ModelCertificates.proof(mapping, labels), "theorem shopStatus"
    [%w[a], %w[a b c], %w[a b b]].each do |wrong|
      assert_raises(RuntimeError) { ModelCertificates.proof(mapping, wrong) }
    end
  end

  def test_only_restricted_strings_can_enter_lean
    [0, nil, "a\nb", 'a"'].each do |value|
      assert_raises(RuntimeError) { ModelCertificates.proof({ "a" => value }, ["a"]) }
    end
  end

  def test_ambiguous_column_overloads_are_rejected
    text = "class ::User\n  def self.pluck: (:id) -> Array[String] | (:id) -> Array[Integer]\nend"
    assert_raises(RuntimeError) { ModelCertificates.result(text, "::User", :pluck, :id) }
  end
end

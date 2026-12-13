# frozen_string_literal: true

# Mutate the decoder, the storage link and the proof inputs independently.
require "minitest/autorun"
require_relative "aggregates"
require_relative "aggregate_certificates"

class AggregateTest < Minitest::Test
  def infer(code, reader = "cents")
    item = { "owner" => "Money", "reader" => reader, "positionals" => ["cents"], "slot" => 0,
             "keywords" => [], "path" => "money.rb", "sha256" => Digest::SHA256.hexdigest(code) }
    defs = Prism.parse(code).value.statements.body.first.body.body.last.body.body
    methods = defs.to_h do |node|
      [node.name.to_s, item.slice("path", "sha256").merge("owner" => "Money::Type", "line" => node.location.start_line)]
    end
    Aggregates.infer(code, item, methods)
  end

  def test_accepts_the_decoder_only_with_the_required_conversion
    original = File.read(File.expand_path("../../test/fixture/shop/app/models/money.rb", __dir__))
    result = infer(original)
    assert_equal "::Money[::Integer] | 0", result.fetch(:scalar_sum)
    refute_includes result.fetch(:rbs), "untyped"
    assert_raises(RuntimeError) { infer(original.sub("Integer(value)", "value")) }
    assert_raises(RuntimeError) { infer(original.sub("when Money then value", "when Money then nil")) }
    assert_raises(RuntimeError) { infer(original, "currency") }
    assert_raises(RuntimeError) { infer(original.sub("value.nil? ? nil", "value.nil? ? false")) }
  end

  def test_distinguishes_widening_and_rejects_unknown_results
    parse = ->(s) { AggregateCertificates.arms(RBS::Parser.parse_type(s)) }
    assert_equal %w[.wrapper .zero], parse.call("::Money[::Integer] | 0")
    assert_equal %w[.wrapper .integer], parse.call("::Money[::Integer] | ::Integer")
    assert_raises(RuntimeError) { parse.call("::Money[::Integer]") }
    assert_raises(RuntimeError) { parse.call("::Money[::String] | 0") }
    assert_raises(RuntimeError) { parse.call("::Money[::Integer] | untyped") }
  end
end

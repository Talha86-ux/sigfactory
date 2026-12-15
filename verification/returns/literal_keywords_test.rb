# frozen_string_literal: true

require "minitest/autorun"
require_relative "../pipeline/chain"
require_relative "readers"

class LiteralKeywordsTest < Minitest::Test
  SOURCE = <<~RUBY
    class LabelOptions
      def self.ready(code, optional: false, style:)
        true
      end
    end
  RUBY

  def candidate(source)
    Readers.find(Prism.parse(source).value)[["LabelOptions", true, "ready"]]
  end

  def test_named_slots_and_opaque_defaults
    evidence = candidate(SOURCE)
    assert_equal [["req", "code"], ["keyreq", "style"], ["key", "optional"]], Readers.parameters(evidence)
    assert_equal "false", evidence[:keywords].fetch("optional")[:type]
    assert_nil candidate(SOURCE.sub("false", "dynamic"))
    assert_nil candidate(SOURCE.sub("style:", "**options"))
    assert_nil candidate(SOURCE.sub("  true", "  style"))
  end

  def test_ruby_and_steep_agree_on_required_and_optional_keys
    evidence = candidate(SOURCE)
    signature = Readers.signature({ owner: "LabelOptions", kind: "class", singleton: true, name: "ready", evidence: })
    assert_includes signature, "(top, style: top, ?optional: top) -> true"
    fixture = Module.new.tap { _1.module_eval(SOURCE) }.const_get(:LabelOptions)
    assert_equal true, fixture.ready("code", style: "plain")
    assert_equal true, fixture.ready("code", style: "plain", optional: nil)
    assert_raises(ArgumentError) { fixture.ready("code", optional: false) }
    assert_raises(ArgumentError) { fixture.ready("code", style: "plain", other: 1) }

    methods = <<~RBS
      class Calls
        def all: () -> true
        def omitted: () -> true
        def missing: () -> void
        def unknown: () -> void
      end
    RBS
    calls = <<~RUBY
      class Calls
        def all = LabelOptions.ready("code", style: "plain", optional: nil)
        def omitted = LabelOptions.ready("code", style: "plain")
        def missing = LabelOptions.ready("code", optional: false)
        def unknown = LabelOptions.ready("code", style: "plain", other: 1)
      end
    RUBY
    diagnostics = Pipeline::Chain.measure({ "app/calls.rb" => calls }, signature + methods)[:diagnostics]
    assert_equal [[4, "Ruby::InsufficientKeywordArguments"], [5, "Ruby::UnexpectedKeywordArgument"]],
                 diagnostics.map { _1.values_at(:line, :id) }.sort
  end
end

# frozen_string_literal: true

# Tests for the total Prism-to-Core-Ruby translator and ivar checker.
#
# Responsibility: verify totality over Prism::Node subclasses, conservative
# havoc mapping for dynamic constructs, sound typing for clean classes, and
# union widening for multi-type writes.
#
# Boundary: unit tests only; does not invoke Lean or Steep.

require "minitest/autorun"
require_relative "translator"
require_relative "ivar_checker"

class SemanticsTranslatorTest < Minitest::Test
  def test_totality_over_prism_node_classes
    all = Sigfactory::Semantics::Translator.all_prism_node_classes
    unhandled = Sigfactory::Semantics::Translator.unhandled_node_classes
    handled = Sigfactory::Semantics::Translator::HANDLED_NODES

    refute_empty all
    assert_equal all.size, (all.select { |c| handled.include?(c) }.size + unhandled.size)
  end

  def test_clean_integer_ivar_is_kept
    source = <<~RUBY
      class Box
        def initialize
          @x = 1
        end
        def x
          @x
        end
      end
    RUBY

    results = Sigfactory::Semantics::IvarChecker.new.check_source(source)
    res = results.fetch(["Box", "@x"])
    refute res.untyped?
    assert_equal [:int], res.types
    assert_empty res.havocs
  end

  def test_multiple_writes_widen_union
    source = <<~RUBY
      class Box
        def initialize
          @x = 1
        end
        def set_str
          @x = "s"
        end
      end
    RUBY

    results = Sigfactory::Semantics::IvarChecker.new.check_source(source)
    res = results.fetch(["Box", "@x"])
    refute res.untyped?
    assert_equal [:int, :str], res.types
  end

  def test_dynamic_calls_produce_havoc_and_refuse_ivar
    [
      'b.instance_variable_set(:@x, "s")',
      'b.send(:instance_variable_set, :@x, "s")',
      ':send.to_proc.call(b, :instance_variable_set, :@x, "s")',
      'b.instance_eval { @x = "s" }',
      'eval("@x = \'s\'")',
      'Box.define_method(:bad) { @x = "s" }',
      'Box.prepend(Mod)',
      'Box.const_set(:X, 1)',
      'module R; refine Box do; def bad; @x = "s"; end; end; end'
    ].each do |snippet|
      source = <<~RUBY
        class Box
          def initialize
            @x = 1
          end
        end
        #{snippet}
      RUBY

      results = Sigfactory::Semantics::IvarChecker.new.check_source(source)
      res = results.fetch(["Box", "@x"])
      assert res.untyped?, "Expected havoc refusal for: #{snippet}"
      refute_empty res.havocs
    end
  end

  def test_subclass_write_widens_union
    source = <<~RUBY
      class Box
        def initialize
          @x = 1
        end
      end
      class Sub < Box
        def bad
          @x = "s"
        end
      end
    RUBY

    results = Sigfactory::Semantics::IvarChecker.new.check_source(source)
    res = results.fetch(["Box", "@x"])
    refute res.untyped?
    assert_equal [:int, :str], res.types
  end

  def test_unhandled_prism_node_maps_to_havoc
    source = <<~RUBY
      class Box
        def initialize
          @x = 1
        end
      end
      alias foo bar
    RUBY

    prog = Sigfactory::Semantics::Translator.new.translate(source)
    refute_empty prog.havocs
    assert prog.havocs.any? { |h| h.reason.include?("AliasMethodNode") }
  end
end

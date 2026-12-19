# frozen_string_literal: true

# Tests for the total Prism-to-Core-Ruby translator and ivar checker,
# including the five precision lemmas in verification/lean/CoreRubyPrecision.lean.
#
# Responsibility: verify totality over Prism::Node subclasses, conservative
# havoc mapping for dynamic constructs, sound typing for clean classes,
# receiver reachability, and narrowed handling of literal include/prepend/extend,
# singleton defs, constant writes, and literal alias/alias_method.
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

  def test_unused_module_and_unrelated_class_do_not_widen
    source = <<~RUBY
      class Box
        def initialize
          @x = 1
        end
      end
      class Unrelated
        def initialize
          @x = "s"
        end
      end
      module Unused
        def bad
          @x = "s"
        end
      end
    RUBY

    results = Sigfactory::Semantics::IvarChecker.new.check_source(source)
    res = results.fetch(["Box", "@x"])
    refute res.untyped?
    assert_equal [:int], res.types
  end

  def test_included_module_write_widens_host
    source = <<~RUBY
      module M
        def bad
          @x = "s"
        end
      end
      class Box
        include M
        def initialize
          @x = 1
        end
      end
    RUBY

    results = Sigfactory::Semantics::IvarChecker.new.check_source(source)
    res = results.fetch(["Box", "@x"])
    refute res.untyped?
    assert_equal [:int, :str], res.types
  end

  def test_precision_lemmas_preserve_integer_ivar
    source = <<~RUBY
      module Helper
        def helper_method
          1
        end
      end
      class Box
        RATE = 100
        include Helper
        prepend Helper
        extend Helper
        def self.make
          @class_var = "ignored_for_instances"
        end
        def initialize
          @x = 1
        end
        def v
          @x
        end
        alias read_x v
        alias_method :get_x, :v
      end
    RUBY

    results = Sigfactory::Semantics::IvarChecker.new.check_source(source)
    res = results.fetch(["Box", "@x"])
    refute res.untyped?, "Expected no havoc, got: #{res.havocs.map(&:reason)}"
    assert_equal [:int], res.types
  end

  def test_dynamic_calls_still_produce_havoc
    [
      'b.instance_variable_set(:@x, "s")',
      'b.send(:instance_variable_set, :@x, "s")',
      ':send.to_proc.call(b, :instance_variable_set, :@x, "s")',
      'b.instance_eval { @x = "s" }',
      'eval("@x = \'s\'")',
      'Box.define_method(:bad) { @x = "s" }',
      'Box.const_set(:X, 1)',
      'module R; refine Box do; def bad; @x = "s"; end; end; end',
      'b.extend(Mod)',
      'def b.bad; @x = "s"; end'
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

  def test_implicit_ancestors_and_const_aliases_widen_box
    [
      <<~RUBY,
        class Box; def initialize; @x = 1; end; end
        class Object; def bad; @x = "s"; end; end
      RUBY
      <<~RUBY,
        class Box; def initialize; @x = 1; end; end
        module M; def bad; @x = "s"; end; end
        module Kernel; include M; end
      RUBY
      <<~RUBY,
        module N; def bad; @x = "s"; end; end
        M2 = N
        class Box; include M2; def initialize; @x = 1; end; end
      RUBY
      <<~RUBY
        class Base; end
        B2 = Base
        class B2; def bad; @x = "s"; end; end
        class Box < Base; def initialize; @x = 1; end; end
      RUBY
    ].each do |source|
      results = Sigfactory::Semantics::IvarChecker.new.check_source(source)
      res = results.fetch(["Box", "@x"])
      assert(res.untyped? || res.types != [:int], "Expected Box#@x not to stay [:int]")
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

  def test_lean_checker_matches_ruby_checker
    sources = [
      "class Box; def initialize; @x = 1; end; end\nclass Other; def f; @x = 's'; end; end",
      "class Box; def initialize; @x = 1; end; end\nclass Sub < Box; def f; @x = 's'; end; end",
      "module M; def f; @x = 's'; end; end\nclass Box; include M; def initialize; @x = 1; end; end",
      "class Box; def initialize; @x = 1; end; def f; eval('@x = \"s\"'); end; end",
      "class Box; def initialize; @x = 1; end; def self.f; @x = 's'; end; end"
    ]
    translator = Sigfactory::Semantics::Translator.new
    checker = Sigfactory::Semantics::IvarChecker.new
    plans = {}
    ruby_maps = {}
    sources.each_with_index do |src, i|
      prog = translator.translate(src)
      plans[i.to_s] = checker.build_plan(prog)
      ruby_maps[i.to_s] = checker.check_program(prog).transform_values(&:types)
    end
    lean_maps = Sigfactory::Semantics::IvarChecker.run_lean_batch(plans)
    assert_equal ruby_maps, lean_maps

    # Verify Lean's reachClosed check refuses an unclosed reach map even when
    # Ruby omits a mixed-in module from reach.
    prog = translator.translate("module M; def f; @x = 's'; end; end\nclass Box; include M; def initialize; @x = 1; end; end")
    bad_plan = checker.build_plan(prog)
    bad_plan["reach"]["Box"] = %w[Box Object Kernel BasicObject]
    out = Sigfactory::Semantics::IvarChecker.run_lean_json(bad_plan)
    assert_nil out["results"].first["types"], "Lean inferIvarType must refuse unclosed reach"

    # Stage 0: Verify Lean's downward reachClosed check refuses a plan where Ruby
    # omits a subclass (Sub < Box) from reach["Box"] or sub["Box"].
    sub_prog = translator.translate("class Box; def initialize; @x = 1; end; end\nclass Sub < Box; def bad; @x = 's'; end; end")
    bad_sub_plan = checker.build_plan(sub_prog)
    bad_sub_plan["reach"]["Box"] = %w[Box Object Kernel BasicObject]
    bad_sub_plan["sub"]["Box"] = %w[Box]
    out_sub = Sigfactory::Semantics::IvarChecker.run_lean_json(bad_sub_plan)
    box_res = out_sub["results"].find { |r| r["klass"] == "Box" && r["ivar"] == "@x" }
    assert_nil box_res["types"], "Lean inferIvarType must refuse plan omitting subclass Sub < Box"

    # Stage 1: Verify rule dispatch and provenance (theorem, axioms, lean_digest).
    prov = box_res["provenance"]
    assert_equal "ivar", prov["rule"]
    assert_equal "Sigfactory.CoreRuby.inferIvarType_sound", prov["theorem"]
    assert_equal %w[propext Classical.choice Quot.sound], prov["axioms"]
    assert_equal Sigfactory::Semantics::IvarChecker.lean_digest, prov["lean_digest"]
  end
end

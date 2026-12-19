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
require "json"
require "open3"
require "tempfile"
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

  def test_newly_handled_nodes_no_unhandled_havoc
    snippets = {
      multi_write_ivar: "class A; def f; @x, y = 1, 2; end; end",
      block_arg: "class A; def f(&b); [1].map(&b); end; end",
      lambda_node: "class A; def f; ->(x) { x }; end; end",
      it_param: "class A; def f; [1].map { it }; end; end",
      splat_assoc_splat: "class A; def f(a, h); [*a]; { **h }; end; end",
      implicit_hash: "class A; def f(x); { x: }; end; end",
      interp_regexp_sym: 'class A; def f(x); /a#{x}/; :"s#{x}"; end; end',
      call_target: "class A; def f(o); o.x, y = 1, 2; end; end",
      defined_and_numref: "class A; def f; defined?(Foo); $1; end; end",
      singleton_class: "class A; class << self; def cls_m; @x = 'cls'; end; end; def initialize; @x = 1; end; end",
      call_index_or_op_write: "class A; def f(o, h); o.x ||= 1; o.y += 1; h[:a] ||= 1; h[:b] += 1; end; end"
    }
    t = Sigfactory::Semantics::Translator.new(hypotheses: %w[H_lib_ivar_frame])
    snippets.each do |label, src|
      prog = t.translate(src)
      unhandled = prog.havocs.select { |h| h.reason.start_with?("unhandled_node:") }
      assert_empty unhandled, "Unexpected unhandled_node havoc for #{label}: #{unhandled.inspect}"
    end
  end

  def test_multi_write_ivar_is_unknown_and_singleton_class_does_not_pollute_instance
    checker = Sigfactory::Semantics::IvarChecker.new
    hyps = %w[H_lib_ivar_frame]

    t = Sigfactory::Semantics::Translator.new(hypotheses: hyps)
    prog1 = t.translate("class A; def initialize; @x = 1; end; def f; @x, y = 1, 2; end; end")
    res1 = checker.check_program_lean(prog1, hypotheses: hyps)
    assert_nil res1[["A", "@x"]].types

    prog2 = t.translate("class A; class << self; def cls_m; @x = 'cls'; end; end; def initialize; @x = 1; end; end")
    res2 = checker.check_program_lean(prog2, hypotheses: hyps)
    assert_equal [:int], res2[["A", "@x"]].types
  end

  def test_attr_accessor_writer_calls_count_as_ivar_writes
    checker = Sigfactory::Semantics::IvarChecker.new
    hyps = %w[H_lib_ivar_frame]
    t = Sigfactory::Semantics::Translator.new(hypotheses: hyps)

    prog1 = t.translate("class A; attr_accessor :x; def initialize; @x = 1; end; def f; self.x = 's'; end; end")
    res1 = checker.check_program_lean(prog1, hypotheses: hyps)
    assert_equal [:int, :str], res1[["A", "@x"]].types

    prog2 = t.translate("class A; attr_accessor :x; def initialize; @x = 1; end; end\ndef g(o); o.x = 's'; end")
    res2 = checker.check_program_lean(prog2, hypotheses: hyps)
    assert_equal [:int, :str], res2[["A", "@x"]].types
  end

  def test_hypotheses_ext_and_reflection_boundary
    checker = Sigfactory::Semantics::IvarChecker.new
    hyps = %w[H_lib_ivar_frame H_rails_generated H_lib_block_self]
    src = <<~RUBY
      class Order < ActiveRecord::Base
        def initialize
          @count = 1
        end
        def run
          render :show
          where(id: 1)
          each_item { @count = 2 }
        end
      end
    RUBY

    t_off = Sigfactory::Semantics::Translator.new
    prog_off = t_off.translate(src)
    assert_nil checker.check_program_lean(prog_off)[["Order", "@count"]].types

    t_on = Sigfactory::Semantics::Translator.new(hypotheses: hyps, rails_generated: %w[where])
    prog_on = t_on.translate(src)
    plan = checker.build_plan(prog_on, hypotheses: hyps)
    out = Sigfactory::Semantics::IvarChecker.run_lean_json(plan)
    row = out["results"].find { |r| r["klass"] == "Order" && r["ivar"] == "@count" }
    assert_equal ["int"], row["types"]
    assert_equal %w[H_lib_block_self H_lib_ivar_frame H_rails_generated], row["provenance"]["hypotheses"]

    refl_src = "class Box; def initialize; @x = 1; end; def bad; instance_variable_set(:@x, 's'); end; end"
    prog_refl = t_on.translate(refl_src)
    assert_nil checker.check_program_lean(prog_refl, hypotheses: hyps)[["Box", "@x"]].types

    send0_src = "class Box; def initialize; @x = 1; end; def f(m); send(m); end; end"
    prog_send0 = t_on.translate(send0_src)
    assert_equal [:int], checker.check_program_lean(prog_send0, hypotheses: hyps)[["Box", "@x"]].types

    send1_src = "class Box; def initialize; @x = 1; end; def f(m); send(m, 's'); end; end"
    prog_send1 = t_on.translate(send1_src)
    assert_nil checker.check_program_lean(prog_send1, hypotheses: hyps)[["Box", "@x"]].types
  end
  # The hypotheses cover library code that leaves app objects alone; the
  # core methods an app uses to do the opposite, and deserializers, stay
  # havoc with them on, while a callable made from a plain literal name does not.
  def test_core_metaprogramming_stays_havoc_under_hypotheses
    t = Sigfactory::Semantics::Translator.new(hypotheses: %w[H_lib_ivar_frame H_rails_generated H_lib_block_self])
    meta = {
      "Box.define_method(:w) { @x = 's' }" => "core_meta:define_method",
      "M.instance_method(:w).bind_call(box)" => "core_meta:bind_call",
      "box.method(:instance_variable_set).call(:@x, 1)" => "core_meta:method",
      "box.method(:send).call(:w)" => "core_meta:method",
      ":send.to_proc.call(box, :w)" => "core_meta:to_proc",
      "YAML.unsafe_load(text)" => "deserialize:YAML.unsafe_load",
      "Marshal.load(bytes)" => "deserialize:Marshal.load",
      "Object.const_set(:Crate, Box)" => "core_meta:const_set",
      "module R; refine(Box) { }; end" => "core_meta:refine"
    }
    meta.each do |src, reason|
      reasons = t.translate(src).havocs.map { _1.reason.to_s }
      assert_includes reasons, reason, src
    end
    assert_empty t.translate("box.method(:w).call").havocs.map { _1.reason.to_s }.grep(/core_meta/)
    assert_empty t.translate("[1].map(&:to_s); :w.to_proc").havocs
  end

  def test_scoped_havoc_at
    hyps = %w[H_lib_ivar_frame H_rails_generated H_lib_block_self]
    t = Sigfactory::Semantics::Translator.new(hypotheses: hyps)
    c = Sigfactory::Semantics::IvarChecker.new

    src = <<~RUBY
      class Comment
        include FullTextSearch[:comment]
        def initialize; @c = 1; end
      end
      class SubComment < Comment
        def initialize; @s = 1; end
      end
      class UsersController
        def initialize; @x = 1; end
      end
    RUBY
    prog = t.translate(src)
    lean = c.check_program_lean(prog, hypotheses: hyps)
    ruby = c.check_program(prog)

    assert_nil lean[["Comment", "@c"]].types
    assert_nil lean[["SubComment", "@s"]].types
    assert_equal [:int], lean[["UsersController", "@x"]].types

    assert_nil ruby[["Comment", "@c"]].types
    assert_nil ruby[["SubComment", "@s"]].types
    assert_equal [:int], ruby[["UsersController", "@x"]].types

    # Unknown receiver `obj.extend(...)` stays unscoped and refuses unrelated classes.
    unscoped = t.translate("class A; def initialize; @x = 1; end; end\ndef f(o); o.extend(M[1]); end")
    assert_nil c.check_program_lean(unscoped, hypotheses: hyps)[["A", "@x"]].types
    assert_nil c.check_program(unscoped)[["A", "@x"]].types
  end

  def test_given_site_types_in_lean_and_ruby
    src = <<~RUBY
      class DomainsController
        def show
          @domain = Domain.new
        end
        def clear
          @domain = nil
        end
      end
    RUBY
    hyps = %w[H_lib_ivar_frame H_checker_site]
    t = Sigfactory::Semantics::Translator.new(
      hypotheses: hyps,
      site_types: { "3:@domain" => ["app/controllers/domains_controller.rb:3:@domain", "::Domain"] }
    )
    c = Sigfactory::Semantics::IvarChecker.new
    prog = t.translate(src)
    plan = c.build_plan(prog, hypotheses: hyps)
    out = Sigfactory::Semantics::IvarChecker.run_lean_json(plan)
    row = out["results"].find { |r| r["klass"] == "DomainsController" && r["ivar"] == "@domain" }

    assert_equal ["::Domain", "nil"], row["types"]
    assert_includes row["provenance"]["hypotheses"], "H_checker_site"
    assert_equal ["app/controllers/domains_controller.rb:3:@domain"], row["provenance"]["sites"]

    # Without H_checker_site in Γ, Lean refuses the plan.
    plan_no_hyp = c.build_plan(prog, hypotheses: %w[H_lib_ivar_frame])
    out_no_hyp = Sigfactory::Semantics::IvarChecker.run_lean_json(plan_no_hyp)
    row_no_hyp = out_no_hyp["results"].find { |r| r["klass"] == "DomainsController" && r["ivar"] == "@domain" }
    assert_nil row_no_hyp["types"]
  end

  def test_value_alias_does_not_refuse_but_class_use_does
    c = Sigfactory::Semantics::IvarChecker.new
    value = "class Box\n  LIMIT = 3\n  MAX = OTHER_LIMIT\n  def initialize; @x = 1; end\nend\n"
    prog = Sigfactory::Semantics::Translator.new.translate(value)
    assert_equal [:int], c.check_program(prog)[["Box", "@x"]].types
    assert_equal [:int], c.check_program_lean(prog)[["Box", "@x"]].types

    [
      "Alias = Gem::Thing\nclass Box\n  include Alias\n  def initialize; @x = 1; end\nend\n",
      "Alias = Gem::Thing\nclass Box < Alias\n  def initialize; @x = 1; end\nend\n",
      "module Outer\n  Alias = Gem::Thing\nend\nclass Box\n  include Outer::Alias\n  def initialize; @x = 1; end\nend\n",
      "Alias = Gem::Thing\nclass Alias\nend\nclass Box\n  def initialize; @x = 1; end\nend\n"
    ].each do |source|
      prog = Sigfactory::Semantics::Translator.new.translate(source)
      assert_nil c.check_program(prog)[["Box", "@x"]].types, source
      assert_nil c.check_program_lean(prog)[["Box", "@x"]].types, source
    end
  end
  # The real Lean gate on a write whose type the checker gives (H_checker_site):
  # the site's type comes back, and without the hypothesis the write is refused.
  def test_gate_binary_takes_a_given_site_type
    gate = File.expand_path("../../bin/core-ruby-ivar-gate", __dir__)
    src = "class DomainsController\n  def show\n    @domain = Domain.new\n  end\n  def clear\n    @domain = nil\n  end\nend\n"
    run = lambda do |hyps|
      Tempfile.create(["gate", ".json"]) do |f|
        f.write(JSON.generate({ "files" => { "app/controllers/domains_controller.rb" => src }, "hypotheses" => hyps,
                                "site_types" => { "app/controllers/domains_controller.rb:3:@domain" => "::Domain" } }))
        f.close
        out, status = Open3.capture2(gate, f.path)
        assert status.success?
        JSON.parse(out)["results"].find { _1["klass"] == "DomainsController" && _1["ivar"] == "@domain" }
      end
    end
    with = run.call(%w[H_lib_ivar_frame H_checker_site])
    assert_includes with["types"], "::Domain"
    assert_includes with["provenance"]["hypotheses"], "H_checker_site"
    assert_nil run.call(%w[H_lib_ivar_frame])["types"]
  end
end

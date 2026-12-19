# frozen_string_literal: true

require "test_helper"

class PlainShadowTest < Minitest::Test
  def test_dynamic_alias_does_not_inherit_equality
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
      File.write(File.join(root, "lib/probe.rb"), <<~'APP')
        module Nodes
          OPS = [%i[equals = ==]].freeze
          OPS.each { |(name, _op, _other)| define_method(name) { |rhs| Node.new } }
          ALIASES = [%i[equals ==]].freeze
          ALIASES.each do |(name, other)|
            alias_method other, name if other
          end
          def helper = "known"
          def forwarded = helper
          def ends_with(value)
            Node.new == value
          end
        end
        class Node
          include Nodes
        end
        class Child < Node
          def compare(value)
            self == value
          end
          def unrelated
            "safe"
          end
        end
        class Literal
          define_method(:==) { |rhs| self }
          def product(value)
            self == value
          end
          def size_text
            "retained"
          end
        end
        class Hidden
          def result(x)
            self == x
          end
        end
        Hidden.class_eval do
          define_method(:==) { |x| "changed" }
        end
        class Aliased
          def alias_result(x)
            self != x
          end
        end
        AliasHost = Aliased
        AliasHost.class_eval do
          define_method(:!=) { |x| "changed" }
        end
        class Indirect
          def name_text
            to_s
          end
        end
        target = Indirect
        target.module_eval do
          define_method(:to_s) { 42 }
        end
        class Outside
          def compare(value)
            Child.new == value
          end
          def ordinary(value)
            self == value
          end
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
      assert_equal 3, methods.count { %w[result name_text alias_result].include?(_1["name"]) }
      assert_equal 3, methods.count { %w[ends_with compare].include?(_1["name"]) }
      methods.each do |row|
        case row["name"]
        when "ends_with", "compare"
          assert_nil row["type"], row.inspect
          assert_includes row["reason"], "alias_method"
        when "product", "result", "name_text", "alias_result"
          assert_nil row["type"]
          assert_includes row["reason"], "define_method"
        when "size_text" then assert_equal "::String", row["type"]
        when "forwarded" then assert_equal "::String", row["type"]
        when "ordinary" then assert_equal "bool", row["type"]
        when "unrelated" then assert_equal "::String", row["type"]
        end
      end
    end
  end

  # `Base.kind(:label)` makes `Base.shown` return 42, so the class method
  # stays untyped; Other has no path to Kinds and keeps its types.
  def test_singleton_class_definition_reaches_class_methods
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
      File.write(File.join(root, "lib/probe.rb"), <<~'APP')
        module Kinds
          def kind(name)
            singleton_class.define_method(name) { 42 }
          end
        end
        class Base
          extend Kinds
          def self.label = "base"
          def self.shown = label
        end
        class Other
          def plain = "o"
          def uses = Other.new.plain
          def self.made = "m"
          def self.calls = made
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
      types = methods.to_h { [[_1["owner"], _1["singleton"], _1["name"]], _1["type"]] }
      shown = methods.find { _1["name"] == "shown" }
      assert_nil shown["type"]
      assert_includes shown["reason"], "singleton(::Base)#label"
      assert_equal "::String", types.fetch(["::Other", false, "uses"])
      assert_equal "::String", types.fetch(["::Other", true, "calls"])
    end
  end

  # Each of these runs a definition of title on a subclass of A, so
  # A#label may return 42 there and stays untyped; Plain has none.
  def test_definitions_through_send_eval_and_removal_reach_their_hosts
    forms = {
      "send" => "B.send(:define_method, :title) { 42 }",
      "public_send" => "B.public_send(:define_method, :title) { 42 }",
      "named send" => "B.__send__(which, :title) { 42 }",
      "instance_eval" => "B.instance_eval { define_method(:title) { 42 } }",
      "instance_exec" => "B.instance_exec { define_method(:title) { 42 } }",
      "string eval" => "::B.class_eval('def title = 42')",
      "eval" => "eval('class B; def title = 42; end')",
      "singleton" => "B.new.define_singleton_method(:title) { 42 }",
      "remove" => "B.send(:remove_method, :title)",
      "undef" => "B.send(:undef_method, :title)",
      "method" => "B.method(:define_method).call(:title) { 42 }",
      "bind_call" => "Module.instance_method(:define_method).bind_call(B, :title) { 42 }",
      "module new" => "B.prepend(Module.new { define_method(:title) { 42 } })"
    }
    forms.each do |label, form|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
        File.write(File.join(root, "lib/probe.rb"), <<~APP)
          class A
            def title = "t"
            def label = title
          end
          class B < A
          end
          class Plain
            def name = "p"
            def shown = Plain.new.name
          end
          class Setup
            def run(which)
              #{form}
            end
          end
        APP
        status, _, err = Shop.sigfactory(root, "init")
        assert_equal 0, status, err
        File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
        status, _, err = Shop.sigfactory(root, "rbs")
        assert_equal 0, status, err
        methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
        types = methods.to_h { [[_1["owner"], _1["name"]], _1["type"]] }
        assert_nil types.fetch(["::A", "label"]), label
        assert_equal "::String", types.fetch(["::Plain", "shown"]), label unless ["named send", "eval", "method", "bind_call", "module new"].include?(label)
      end
    end
  end

  # A send that passes only a name the text does not spell reaches no
  # definer: each of them, called so, raises or changes nothing.
  def test_a_send_of_a_bare_computed_name_defines_nothing
    receivers = [Module.new, Class.new, Object.new]
    snapshot = lambda do |object|
      holder = object.singleton_class
      tables = [holder.instance_methods(false), holder.private_instance_methods(false), holder.ancestors]
      tables += [object.instance_methods(false), object.private_instance_methods(false), object.ancestors] if object.is_a?(Module)
      tables
    end
    (Sigfactory::PlainShadows::BARE_INERT | Sigfactory::Redefined::DEFINERS).each do |name|
      receivers.each do |object|
        next unless object.respond_to?(name, true)

        before = snapshot.(object)
        begin
          object.__send__(name)
        rescue ArgumentError, LocalJumpError
          next
        end
        assert_equal before, snapshot.(object), "#{name} on #{object.class}"
      end
    end
  end

  def test_a_send_of_a_bare_computed_name_keeps_the_ancestor_result
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
      File.write(File.join(root, "lib/probe.rb"), <<~APP)
        class A
          def title = "t"
          def label = title
        end
        class B < A
        end
        class Setup
          def run(which)
            B.send(which)
            B.new.public_send(which)
          end
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
      types = methods.to_h { [[_1["owner"], _1["name"]], _1["type"]] }
      assert_equal "::String", types.fetch(["::A", "label"])
    end
  end

  # A computed name with a literal affix no runner has reaches none of
  # them; one whose affix a runner has may still be that runner.
  def test_a_send_of_a_name_with_a_foreign_affix_keeps_the_ancestor_result
    { %q(B.new.send("#{which}=", 1)) => "::String", %q(B.send("define_#{which}", :title) { 42 }) => nil, %q(B.send(:"#{which}_eval", "def title = 42")) => nil }.each do |form, expected|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
        File.write(File.join(root, "lib/probe.rb"), <<~APP)
          class A
            def title = "t"
            def label = title
          end
          class B < A
          end
          class Setup
            def run(which)
              #{form}
            end
          end
        APP
        status, _, err = Shop.sigfactory(root, "init")
        assert_equal 0, status, err
        File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
        status, _, err = Shop.sigfactory(root, "rbs")
        assert_equal 0, status, err
        methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
        types = methods.to_h { [[_1["owner"], _1["name"]], _1["type"]] }
        expected ? assert_equal(expected, types.fetch(["::A", "label"]), form) : assert_nil(types.fetch(["::A", "label"]), form)
      end
    end
  end

  # A method_missing that passes the missed call on as it came runs a call
  # the texts write, which counts where it is written.
  def test_a_method_missing_that_passes_the_call_on_keeps_the_ancestor_result
    { "" => "::String", "Wrap.new(B).define_method(:title) { 42 }" => nil }.each do |call, expected|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
        File.write(File.join(root, "lib/probe.rb"), <<~APP)
          class A
            def title = "t"
            def label = title
          end
          class B < A
          end
          class Wrap < BasicObject
            def initialize(target)
              @target = target
            end
            def method_missing(name, *args, **kwargs, &block)
              @target.send(name, *args, **kwargs, &block)
            end
          end
          #{call}
        APP
        status, _, err = Shop.sigfactory(root, "init")
        assert_equal 0, status, err
        File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
        status, _, err = Shop.sigfactory(root, "rbs")
        assert_equal 0, status, err
        methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
        types = methods.to_h { [[_1["owner"], _1["name"]], _1["type"]] }
        expected ? assert_equal(expected, types.fetch(["::A", "label"]), call) : assert_nil(types.fetch(["::A", "label"]), call)
      end
    end
  end
end

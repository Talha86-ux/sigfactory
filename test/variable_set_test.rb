# frozen_string_literal: true

require "test_helper"

# instance_variable_set writes a variable the checker never sees written,
# on whatever object it is called on, so a type made of the other writes
# would be too narrow.
class VariableSetTest < Minitest::Test
  def test_a_write_by_name_on_another_object_leaves_the_variable_untyped
    [
      ["box.instance_variable_set(:@x, \"s\")", nil],
      ["box.send(:instance_variable_set, \"@x\", \"s\")", nil],
      ["box.instance_variable_set(which, \"s\")", nil],
      ["box.public_send(which, :@x, \"s\")", nil],
      ["box.instance_variable_set(:@y, \"s\")", "::Integer"],
      ["box.public_send(:size)", "::Integer"],
      [":instance_variable_set.to_proc.call(box, :@x, \"s\")", nil],
      ["which.to_proc.call(box, :@x, \"s\")", nil],
      ["m = \"instance_\" + \"variable_set\"\nbox.method(:send).call(m, :@x, \"s\")", nil],
      ["m = \"instance_\" + \"variable_set\"\nbox.public_send(:send, m, :@x, \"s\")", nil],
      ["m = \"instance_\" + \"variable_set\"\n:send.to_proc.call(box, m, :@x, \"s\")", nil],
      ["m = \"instance_\" + \"variable_set\"\nbox.send(:__send__, m, :@x, \"s\")", nil],
      ["box.instance_eval(\"@x = 's'\")", nil],
      ["box.instance_eval { binding }.eval(\"@x = 's'\")", nil],
      ["box.instance_eval { @x = \"s\" }", nil],
      ["box.instance_exec(\"s\") { |s| @x = s }", nil],
      ["Box.class_eval(\"def z = @x = 's'\")", nil],
      ["box.instance_eval(\"instance_\" + \"variable_set(:@x, 's')\")", nil],
      ["box.instance_eval(\"@y = 's'\")", "::Integer"],
      ["box.singleton_class.define_method(:w) { @x = \"s\" }", nil],
      ["Box.define_method(:w) { @x = \"s\" }", nil],
      ["Box.define_method(:x=) { |v| @x = v }", nil],
      ["ERB.new(\"<% @x = 's' %>\").result(box.instance_eval { binding })", nil],
      ["ERB.new(\"<% @x = 's' %>\").result(box.instance_eval(\"binding\"))", nil],
      ["Box.attr_writer(:x)", nil],
      ["Box.class_eval { attr_writer :x }", nil],
      ["Box.send(:attr_accessor, :x)", nil],
      ["Box.send(:attr_accessor, :y)", "::Integer"],
      ["box.size", "::Integer"]
    ].each do |call, expected|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
        File.write(File.join(root, "lib/probe.rb"), <<~APP)
          class Box
            def initialize = @x = 1
            def v = @x
            def size = 1
          end

          class Other
            def poke(box, which)
              #{call}
            end
          end
        APP
        status, _, err = Shop.sigfactory(root, "init")
        assert_equal 0, status, err
        File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
        status, _, err = Shop.sigfactory(root, "rbs")
        assert_equal 0, status, err
        decisions = JSON.parse(File.read(File.join(root, ".sigfactory/results.json")))
        v = decisions.fetch("methods").find { _1["owner"] == "::Box" && _1["name"] == "v" }
        expected ? assert_equal(expected, v["type"], [call, v].inspect) : assert_nil(v["type"], [call, v].inspect)
      end
    end
  end
  # A literal write on self in a class's def lands on that class's objects
  # and its subclasses' alone, so another class's variable of the name
  # keeps its type; in a block it may land anywhere.
  def test_a_write_by_name_on_self_reaches_the_class_family_alone
    [
      ["def reset = instance_variable_set(:@x, \"s\")", nil, "::Integer"],
      ["def reset = self.instance_variable_set(\"@x\", \"s\")", nil, "::Integer"],
      ["def reset = [1].each { instance_variable_set(:@x, \"s\") }", nil, nil]
    ].each do |reset, box, crate|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
        File.write(File.join(root, "lib/probe.rb"), <<~APP)
          class Box
            def initialize = @x = 1
            def v = @x
            #{reset}
          end

          class Small < Box
            def w = @x
          end

          class Crate
            def initialize = @x = 1
            def v = @x
          end
        APP
        status, _, err = Shop.sigfactory(root, "init")
        assert_equal 0, status, err
        File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
        status, _, err = Shop.sigfactory(root, "rbs")
        assert_equal 0, status, err
        methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
        type = ->(owner) { methods.find { _1["owner"] == owner && _1["name"] == "v" }.fetch("type") }
        box ? assert_equal(box, type.("::Box"), reset) : assert_nil(type.("::Box"), reset)
        crate ? assert_equal(crate, type.("::Crate"), reset) : assert_nil(type.("::Crate"), reset)
      end
    end
  end
  # Only a class statement at the top with a plain name surely opens the
  # class it names; otherwise a write on self counts on every class.
  def test_a_write_on_self_in_a_class_the_text_may_not_name_counts_everywhere
    [
      "Box = Crate\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "eval(\"Box = Crate\")\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "Object.method(:const_set).call(:Box, Crate)\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "RubyVM::InstructionSequence.compile(\"Box = Crate\").eval\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "require \"erb\"\nERB.new(\"<% Object.const_set(:Box, Crate) %>\").result\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "Object.const_get(\"RubyVM::InstructionSequence\").compile(\"Box = Crate\").eval\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "name = \"probe/box\"\nrequire name\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "module Kernel\n  alias ev eval\nend\nev(\"Box = Crate\")\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "module Kernel\n  alias_method :ev, :eval\nend\nev(\"Box = Crate\")\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "class Module\n  alias cs const_set\nend\nObject.cs(:Box, Crate)\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "Module.send(:alias_method, :cs, :const_set)\nObject.cs(:Box, Crate)\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "Module.instance_method(:alias_method).bind_call(Kernel, :ev, :eval)\nev(\"Box = Crate\")\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "send(:eval, \"Box = Crate\")\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "Object.send(:const_get, :Kernel).send(:load, \"box.rb\")\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n",
      "module Other\n  class Crate\n    def reset = instance_variable_set(:@x, \"s\")\n  end\nend\n",
      "class Box\n  def initialize(c) = @c = c\n  def instance_variable_set(*) = @c.instance_variable_set(*)\n  def reset = instance_variable_set(:@x, \"s\")\nend\n"
    ].each do |extra|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
        File.write(File.join(root, "lib/probe.rb"), "class Crate\n  def initialize = @x = 1\n  def v = @x\nend\n#{extra}")
        status, _, err = Shop.sigfactory(root, "init")
        assert_equal 0, status, err
        File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
        status, _, err = Shop.sigfactory(root, "rbs")
        assert_equal 0, status, err
        methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
        assert_nil methods.find { _1["owner"] == "::Crate" && _1["name"] == "v" }.fetch("type"), extra
      end
    end
  end
end

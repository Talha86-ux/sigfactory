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
  # A module's def writes on an object of a class no static mixin names
  # when a text mixes the module in by a call, or takes its method out.
  def test_a_module_mixed_in_by_a_call_leaves_its_variables_untyped
    [
      ["Box.include(M)", nil],
      ["box.extend(M)", nil],
      ["Box.class_eval(\"include M\")", nil],
      ["Box.send(:include, M)", nil],
      ["Box.define_method(:w, M.instance_method(:w))", nil],
      ["M.instance_method(:w).bind_call(box)", nil],
      ["box.singleton_class.include(M)", nil],
      ["M.instance_method(:w).bind(box).call", nil],
      ["M.send(:append_features, Box)", nil],
      ["M.send(:extend_object, box)", nil],
      ["M.send(:prepend_features, Box)", nil],
      ["Module.new { refine(Box) { import_methods M } }", nil],
      ["box.size", "::Integer"]
    ].each do |call, expected|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
        File.write(File.join(root, "lib/probe.rb"), <<~APP)
          module M
            def w = @x = "s"
          end

          class Box
            def initialize = @x = 1
            def v = @x
            def size = 1
          end

          class Other
            def poke(box)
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
  # A module a class mixes in writes on the class's objects, so the class's
  # variable takes the module's writes, through a module the module mixes
  # in too.
  def test_a_class_takes_the_writes_of_the_modules_it_mixes_in
    [
      ["include N", "::Integer | ::String"],
      ["include M", "::Integer | ::String"],
      ["include O", nil],
      ["prepend N", nil],
      ["include(*[N])", nil],
      ["include const_get(:N)", nil],
      ["", "::Integer"]
    ].each do |mixin, expected|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
        File.write(File.join(root, "lib/probe.rb"), <<~APP)
          module N
            def w = @x = "s"
          end

          module M
            include N
          end

          module O
            attr_writer :x
          end

          class Box
            #{mixin}
            def initialize = @x = 1
            def v = @x
          end
        APP
        status, _, err = Shop.sigfactory(root, "init")
        assert_equal 0, status, err
        File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
        status, _, err = Shop.sigfactory(root, "rbs")
        assert_equal 0, status, err
        decisions = JSON.parse(File.read(File.join(root, ".sigfactory/results.json")))
        v = decisions.fetch("methods").find { _1["owner"] == "::Box" && _1["name"] == "v" }
        expected ? assert_equal(expected, v["type"], [mixin, v].inspect) : assert_nil(v["type"], [mixin, v].inspect)
      end
    end
  end
end

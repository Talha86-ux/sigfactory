# frozen_string_literal: true

require "test_helper"
require "sigfactory/closed_world"
require "sigfactory/receivers"
require "sigfactory/workspace"

# ClosedWorld is the one entry the typing rules ask whether a method may be
# replaced, so it loads on its own and gives the defs Redefined reads.
class ClosedWorldTest < Minitest::Test
  def test_a_def_another_definition_may_replace_is_named_with_its_reason
    texts = { "lib/box.rb" => "class Box\n  def x = 1\n  define_method(:x) { 2 }\n  def y = 3\nend\n" }

    assert_equal({ ["lib/box.rb", 2] => "define_method at lib/box.rb:3 may replace it" }, Sigfactory::ClosedWorld.replaceable_defs(texts))
  end

  def test_a_plain_project_asks_it_for_the_calls_a_dynamic_definition_may_shadow
    texts = { "lib/box.rb" => "class Box\n  def x = 1\nend\n" }
    hierarchy = Sigfactory::Receivers.hierarchy(parents: {}, modules: Set.new, mixins: {})

    assert_instance_of Sigfactory::PlainShadows, Sigfactory::ClosedWorld.shadowed_calls(texts, hierarchy)
  end

def test_instance_variable_set_defined_another_way_counts_as_a_redefinition
  own = "class Box\n  def reset = instance_variable_set(:@x, 1)\nend\n"
  ["def instance_variable_set(n, v) = nil", "define_method(:instance_variable_set) { |n, v| }", "alias_method :instance_variable_set, :fwd", "send(:define_method, name) { }"].each do |line|
    texts = { "lib/box.rb" => own, "lib/crate.rb" => "class Crate\n  def fwd(n, v) = nil\n  #{line}\nend\n" }

    assert Sigfactory::ClosedWorld.may_define?(texts, "instance_variable_set"), line
    names, = Sigfactory::Workspace.variable_sets(texts)
    assert_includes names.keys, "@x", line
  end
  refute Sigfactory::ClosedWorld.may_define?({ "lib/box.rb" => own }, "instance_variable_set")
end

  def test_the_rules_read_one_list_of_each_kind_of_runner
    assert_same Sigfactory::ClosedWorld::SENDS, Sigfactory::Redefined::SENDS
    assert_same Sigfactory::ClosedWorld::SENDS, Sigfactory::PlainShadows::SENDS
    assert_same Sigfactory::ClosedWorld::METHOD_OBJECTS, Sigfactory::PlainShadows::REFLECTS
    assert_includes Sigfactory::ClosedWorld::METHOD_OBJECTS, :public_instance_method
  end

  # Each method-object call raises without the name it holds, so a call
  # with no argument hands out no callable (ClosedWorld.method_object?).
  def test_a_method_object_call_with_no_argument_raises
    refute Sigfactory::ClosedWorld.method_object?([])
    Sigfactory::ClosedWorld::METHOD_OBJECTS.each do |name|
      [Module.new, Class.new, Object.new].each do |object|
        next unless object.respond_to?(name, true)

        assert_raises(ArgumentError, "#{name} on #{object.class}") { object.__send__(name) }
      end
    end
  end

  # A reader named method on another object, called with no argument,
  # makes no call an alias of a definer.
  def test_a_reader_named_method_leaves_the_other_defs_closed
    texts = { "lib/box.rb" => "class Box\n  def title = \"t\"\n  def verb(request) = request.method\n  alias_method :label, :title\nend\n" }
    assert_empty Sigfactory::ClosedWorld.replaceable_defs(texts)
    texts = { "lib/box.rb" => "class Box\n  def title = \"t\"\n  def verb(request, name) = request.method(name)\n  alias_method :label, :title\nend\n" }
    refute_empty Sigfactory::ClosedWorld.replaceable_defs(texts)
  end
end

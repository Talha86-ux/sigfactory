# frozen_string_literal: true

require "test_helper"
require "sigfactory/closed_world"
require "sigfactory/receivers"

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

  def test_the_rules_read_one_list_of_each_kind_of_runner
    assert_same Sigfactory::ClosedWorld::SENDS, Sigfactory::Redefined::SENDS
    assert_same Sigfactory::ClosedWorld::SENDS, Sigfactory::PlainShadows::SENDS
    assert_same Sigfactory::ClosedWorld::METHOD_OBJECTS, Sigfactory::PlainShadows::REFLECTS
    assert_includes Sigfactory::ClosedWorld::METHOD_OBJECTS, :public_instance_method
  end
end

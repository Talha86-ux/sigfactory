# frozen_string_literal: true

require "minitest/autorun"
require_relative "environment"

class ReaderEnvironmentTest < Minitest::Test
  def setup
    @key = ["shop", "lib/shop.rb", "Shop::Item", false, "available?"]
    method = { "owner" => @key[2], "kind" => "class", "singleton" => false, "name" => @key.last, "path" => @key[1],
               "evidence" => { "type" => "false", "assumptions" => [] } }
    @inventory = { "lock" => "same", "gems" => [{ "name" => "shop", "methods" => [method, {}] }] }
    @owners = {
      "Shop" => { "kind" => "module", "public" => true },
      "Shop::Item" => { "kind" => "class", "public" => true, "parent" => "Shop::Base" },
      "Shop::Base" => { "kind" => "class", "public" => true, "parent" => "Object" },
      "Object" => { "kind" => "class", "public" => true }
    }
    @readers = { "matched" => [@key], "gaps" => [], "widened" => [], "conflicts" => [] }
    @boot = { "lock" => "same", "owners" => @owners, "readers" => @readers }
  end

  def assemble = ReaderEnvironment.new(@inventory, @boot).assemble

  def test_namespace_and_parent_closure_stops_at_core
    text, report = assemble
    assert_includes text, "module ::Shop\nend"
    assert_includes text, "class ::Shop::Base < ::Object"
    assert_includes text, "class ::Shop::Item < ::Shop::Base\n  def available?: () -> false"
    refute_includes text, "class ::Object"
    assert_equal({ candidates: 2, emitted: 1, rejected: 0, without_inference: 1 }, report[:coverage]["shop"])
  end

  def test_unresolved_owner_does_not_create_an_empty_shell
    @owners["Shop::Base"]["parent"] = nil
    text, report = assemble
    assert_empty text.strip
    assert_match(/parent/, report[:rejected].first[:reason])
    @owners["Shop::Base"]["public"] = false
    assert_match(/private/, assemble.last[:rejected].first[:reason])
  end

  def test_a_known_join_does_not_hide_an_unknown_override
    @readers["conflicts"] << { "base" => @key }
    assert_empty assemble.first.strip
    @readers["widened"] << { "base" => @key, "assumption" => "boolean", "children" => [] }
    assert_includes assemble.first, "available?: () -> bool"
    @readers["gaps"] << { "base" => @key, "gaps" => [{ "reason" => "unknown override" }] }
    assert_empty assemble.first.strip
  end

  def test_other_lock_is_rejected
    @boot["lock"] = "different"
    assert_raises(RuntimeError) { assemble }
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "tempfile"
require_relative "../lib/sigfactory/core_ivar"

class CoreIvarTest < Minitest::Test
  def test_fails_closed_when_checker_env_missing
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    ENV.delete("SIGFACTORY_CORE_CHECKER")
    vars = [Sigfactory::Results::Variable.new(owner: "::Box", name: "@x", type: "::Integer", reason: nil)]
    gated = Sigfactory::CoreIvar.gate(vars, { "box.rb" => "class Box; def initialize; @x = 1; end; end" })
    assert_nil gated.first.type
    assert_match(/checker unavailable/, gated.first.reason)
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end

  def test_fails_closed_when_checker_refuses_variable
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    Tempfile.create(["fake-checker", ".rb"]) do |f|
      f.write("#!/usr/bin/env ruby\nputs '{\"results\":[{\"klass\":\"Box\",\"ivar\":\"@x\",\"types\":null}]}'\n")
      f.close
      File.chmod(0o755, f.path)
      ENV["SIGFACTORY_CORE_CHECKER"] = f.path

      vars = [Sigfactory::Results::Variable.new(owner: "::Box", name: "@x", type: "::Integer", reason: nil)]
      gated = Sigfactory::CoreIvar.gate(vars, { "box.rb" => "class Box; def initialize; @x = 1; end; end" })
      assert_nil gated.first.type
      assert_match(/refused by Lean checker/, gated.first.reason)
    end
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end

  def test_keeps_rounds_type_when_checker_accepts_the_same_type
    gated = with_checker(%w[str int]) { gate("::Integer | ::String") }
    assert_equal "::Integer | ::String", gated.type
    assert_nil gated.reason
  end

  def test_withdraws_when_checker_type_is_wider_than_rounds
    gated = with_checker(%w[int str]) { gate("::Integer") }
    assert_nil gated.type
    assert_match(/Lean type ::Integer \| ::String differs from rounds ::Integer/, gated.reason)
  end

  def test_withdraws_when_checker_type_differs_from_rounds
    gated = with_checker(%w[str]) { gate("::Integer") }
    assert_nil gated.type
    assert_match(/differs from rounds/, gated.reason)
  end

  def test_never_types_a_variable_the_rounds_left_untyped
    gated = with_checker(%w[int]) { gate(nil, reason: "read before write") }
    assert_nil gated.type
    assert_equal "read before write", gated.reason
  end

  def test_withdraws_on_unmapped_checker_type
    gated = with_checker(%w[proc]) { gate("::Integer") }
    assert_nil gated.type
    assert_match(/unmapped type/, gated.reason)
  end

  def test_refuse_all_keeps_the_reason_of_an_untyped_variable
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    ENV.delete("SIGFACTORY_CORE_CHECKER")
    gated = gate(nil, reason: "read before write")
    assert_equal "read before write", gated.reason
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end

  def test_members_split_only_top_level_unions
    assert_equal ["::Array[::Integer | ::String]", "nil"],
      Sigfactory::CoreIvar.members("nil | ::Array[::Integer | ::String]")
  end

  private

  def gate(type, reason: nil)
    vars = [Sigfactory::Results::Variable.new(owner: "::Box", name: "@x", type: type, reason: reason)]
    Sigfactory::CoreIvar.gate(vars, { "box.rb" => "class Box; def initialize; @x = 1; end; end" }).first
  end

  def with_checker(types)
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    Tempfile.create(["fake-checker", ".rb"]) do |f|
      row = JSON.generate({ "results" => [{ "klass" => "Box", "ivar" => "@x", "types" => types }] })
      f.write("#!/usr/bin/env ruby\nputs #{row.inspect}\n")
      f.close
      File.chmod(0o755, f.path)
      ENV["SIGFACTORY_CORE_CHECKER"] = f.path
      yield
    end
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end
end

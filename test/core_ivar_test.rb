# frozen_string_literal: true

require "minitest/autorun"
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

  def test_accepts_only_checker_approved_types
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    Tempfile.create(["fake-checker", ".rb"]) do |f|
      f.write("#!/usr/bin/env ruby\nputs '{\"results\":[{\"klass\":\"Box\",\"ivar\":\"@x\",\"types\":[\"int\",\"str\"]}]}'\n")
      f.close
      File.chmod(0o755, f.path)
      ENV["SIGFACTORY_CORE_CHECKER"] = f.path

      vars = [Sigfactory::Results::Variable.new(owner: "::Box", name: "@x", type: "::Integer", reason: nil)]
      gated = Sigfactory::CoreIvar.gate(vars, { "box.rb" => "class Box; def initialize; @x = 1; end; end" })
      assert_equal "::Integer | ::String", gated.first.type
      assert_nil gated.first.reason
    end
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end
end

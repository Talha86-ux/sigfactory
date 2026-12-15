# frozen_string_literal: true

require "minitest/autorun"
require_relative "readers"
require_relative "../pipeline/chain"

class BranchReturnsTest < Minitest::Test
  def reader(body)
    source = "class TicketState; #{body}; end"
    Readers.find(Prism.parse(source).value)[["TicketState", true, "ready"]]
  end

  def test_nested_literal_returns
    evidence = reader('def self.ready(done, failed); return nil if failed; if done; "ready"; else; :queued; end; end')
    assert_equal "::String | ::Symbol | nil", evidence[:type]
    assert_equal 1, evidence[:branches][:argument]
    assert_equal "nil", evidence[:branches][:yes][:result]
    assert_equal 0, evidence[:branches][:no][:argument]
    assert_equal "bool", reader("def self.ready; unless @missing; true; else; false; end; end")[:type]
  end

  def test_declines_a_condition_that_can_return_another_value
    body = 'def self.ready(flag); if flag && (return :outside); "ready"; else; "waiting"; end; end'
    assert_nil reader(body)
    scope = Module.new
    scope.module_eval("class TicketState; #{body}; end")
    assert_equal :outside, scope.const_get(:TicketState).ready(true)
    assert_equal "waiting", scope.const_get(:TicketState).ready(false)
  end

  def test_missing_else_includes_nil_and_keeps_the_checker_error
    body = 'def self.ready(flag); "ready" if flag; end'
    evidence = reader(body)
    assert_equal "::String | nil", evidence[:type]
    assert_nil evidence[:branches][:no][:line]
    signature = Readers.signature({ owner: "TicketState", kind: "class", singleton: true, name: "ready", evidence: })
    scope = Module.new
    scope.module_eval("class TicketState; #{body}; end")
    fixture = scope.const_get(:TicketState)
    assert_nil fixture.ready(nil)
    assert_nil fixture.ready(false)
    assert_equal "ready", fixture.ready("")
    assert_equal "ready", fixture.ready(0)

    calls = "class Probe\n def yes = TicketState.ready(true)\n def wrong = TicketState.ready(false)\nend"
    types = "class Probe\n def yes: () -> (String | nil)\n def wrong: () -> String\nend"
    failures = Pipeline::Chain.measure({ "app/probe.rb" => calls }, signature + types)[:diagnostics]
    assert_equal [[3, "Ruby::MethodBodyTypeMismatch"]], failures.map { _1.values_at(:line, :id) }
  end
end

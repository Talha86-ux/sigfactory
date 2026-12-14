# frozen_string_literal: true

# Runs assert_redirected_to in an integration test of the booted
# application, on responses of its own with each status a redirect can
# give: with no status, with the response's own status, and with another
# destination. It hands the contract each status and whether the
# assertion with no status passed.

require_relative "../../../conformance"

Contracts::Conformance.run("redirect_assertions", plan: :required) do |check|
  require "active_support/test_case"
  require "action_dispatch/testing/integration"

  target = "/records"
  failed = lambda do |&block|
    block.call
    false
  rescue Minitest::Assertion
    true
  end
  assert = lambda do |given, code|
    session = Class.new(ActionDispatch::IntegrationTest)
    session.app = ->(_) { [code, { "location" => "http://test.host#{target}" }, [""]] }
    test = session.new("redirect_assertion")
    test.host! "test.host"
    test.get("/")
    options = given.nil? ? {} : { status: given }
    confirmations = [test.assert_redirected_to(target, **options), test.assert_redirected_to(/records\z/, **options),
      test.assert_redirected_to(target, options, "redirect must match")]
    check.holds("assert_redirected_to with #{given.inspect} on #{code} returns true in each form") { confirmations.all? { _1.equal?(true) } }
    check.holds("assert_redirected_to with #{given.inspect} refuses another destination") do
      failed.() { test.assert_redirected_to("/different", **options) }
    end
    { status: code, default: !failed.() { test.assert_redirected_to(target) } }
  end

  rows = check.observing { [[nil, 302], [:see_other, 303], [307, 307], [304, 304], [:ok, 200]].map { assert.(*_1) } }
  check.holds("the assertion with no status passes on a redirection alone") { rows.map { _1[:default] } == [true, true, true, true, false] }
  check.saw(assertions: rows)
end

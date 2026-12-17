# frozen_string_literal: true

# Calls render on a controller of its own with plain:, html:, json:,
# inline:, and an empty body, and hands the contract the class of what
# each gave and whether it is the response's body.

require_relative "../../../conformance"

Contracts::Conformance.run("controller_renders", plan: :required) do |check|
  require "action_controller"
  require "action_view"
  require "action_dispatch/testing/test_request"

  run = lambda do |options|
    instance = ActionController::Base.new
    instance.set_request!(ActionDispatch::TestRequest.create)
    instance.set_response!(ActionDispatch::Response.new)
    given = instance.render(**options)
    [given.class.name, given == instance.response_body.join]
  end

  seen = check.observing do
    found = {
      "plain" => run.(plain: "ok"), "html" => run.(html: "<b>ok</b>".html_safe), "json" => run.(json: { "a" => 1 }),
      "inline" => run.(inline: "<%= 1 + 1 %>"), "nothing" => run.(body: nil)
    }
    check.holds("each render gives a String, the body it set") { found.values.all? { |name, body| Object.const_get(name) <= String && body } }
    found
  end
  check.saw(**seen.transform_keys(&:to_sym))
end

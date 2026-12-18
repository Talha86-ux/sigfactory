# frozen_string_literal: true

# Calls redirect_to and head on a controller of its own and hands the
# contract what each call gave and the status the response got: a plain
# redirect, one with a status as a keyword, one with a status symbol in
# the options hash, one with a flash key, redirect_back_or_to with a
# referer of the same host and with none, head with a code, and head
# with a symbol. It also checks that a controller whose class answers
# the private _extract_redirect_to_status ahead of Action Pack's gets
# what the override gives from redirect_to and redirect_back_or_to, which
# is why the contract names that method in calls:.

require_relative "../../../conformance"

Contracts::Conformance.run("controller_results", plan: :required) do |check|
  require "action_controller"
  require "action_dispatch/testing/test_request"

  controller = lambda do
    instance = ActionController::Base.new
    instance.set_request!(ActionDispatch::TestRequest.create)
    instance.set_response!(ActionDispatch::Response.new)
    instance
  end
  run = lambda do |&call|
    instance = controller.()
    [call.(instance), instance.response.status]
  end

  seen = check.observing do
    found = {
      "redirect" => run.() { _1.redirect_to("/parcels") },
      "redirect_status" => run.() { _1.redirect_to("/parcels", status: :see_other) },
      "redirect_code" => run.() { _1.redirect_to("/parcels", status: 301) },
      "redirect_flash" => run.() { _1.redirect_to("/parcels", notice: "Sent") },
      "back" => run.() { _1.request.env["HTTP_REFERER"] = "http://test.host/desk"; _1.redirect_back_or_to("/parcels") },
      "back_fallback" => run.() { _1.redirect_back_or_to("/parcels", status: :see_other) },
      "head" => run.() { _1.head(204) },
      "head_symbol" => run.() { _1.head(:ok) }
    }
    check.holds("each redirect gives an Integer, the status it set") { found.select { _1.start_with?("redirect", "back") }.values.all? { |given, status| given.is_a?(Integer) && given == status } }
    check.holds("head gives true") { found.select { _1.start_with?("head") }.values.all? { |given, _| given == true } }
    overriding = Class.new(ActionController::Base) do
      private def _extract_redirect_to_status(_options, _response_options) = "302"
    end
    check.holds("redirect_to and redirect_back_or_to give what an override of _extract_redirect_to_status gives") do
      [->(instance) { instance.redirect_to("/parcels") }, ->(instance) { instance.redirect_back_or_to("/parcels") }].all? do |call|
        instance = overriding.new
        instance.set_request!(ActionDispatch::TestRequest.create)
        instance.set_response!(ActionDispatch::Response.new)
        call.(instance) == "302"
      end
    end
    # A module ahead of Redirecting that the contract read for redirect_to
    # alone can hold the helper too, as an app that reopens
    # ActionController::Instrumentation does.
    reopened = Module.new do
      private def _extract_redirect_to_status(_options, _response_options) = "303"
    end
    instrumented = Class.new(ActionController::Base) { include reopened }
    check.holds("a module ahead of Redirecting that defines _extract_redirect_to_status decides what redirect_to gives") do
      instance = instrumented.new
      instance.set_request!(ActionDispatch::TestRequest.create)
      instance.set_response!(ActionDispatch::Response.new)
      instance.redirect_to("/parcels") == "303"
    end
    found
  end
  check.saw(**seen.transform_keys(&:to_sym))
end

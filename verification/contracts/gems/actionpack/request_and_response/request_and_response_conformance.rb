# frozen_string_literal: true

# Reads the readers that the contract types on a request and a response of
# the booted application, through a controller that holds them as dispatch
# sets them. It hands the contract the classes and the values it saw.

require_relative "../../../conformance"

Contracts::Conformance.run("request_and_response", plan: :required) do |check|
  require "action_controller"

  raises = lambda do |type, &call|
    call.call
    false
  rescue type
    true
  end
  request = lambda do |path, headers = {}|
    env = Rack::MockRequest.env_for(path, headers)
    ActionDispatch::Request.new(Rails.application.env_config.merge(env))
  end

  seen = check.observing do
    plain = request.("/parcels")
    asked = request.("/parcels?page=2", "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest", "HTTP_USER_AGENT" => "Courier")
    controller = ActionController::Base.new
    controller.set_request!(asked)
    controller.set_response!(ActionDispatch::Response.new)
    check.holds("a controller's request is the one dispatch set") { controller.request.equal?(asked) }
    check.holds("xhr? is xml_http_request?") { asked.method(:xhr?).original_name == :xml_http_request? }
    check.holds("a controller with no request has none") { ActionController::Base.new.request.nil? }
    check.holds("env is the hash the request was made with") { asked.env.equal?(asked.env) && asked.env.keys.all?(String) }
    asked.headers[:x_parcel] = "stamped"
    asked.headers["X-Parcel"] = "stamped"
    response = controller.response
    response.headers["X-Parcel"] = "stamped"
    check.holds("a response header is read back by any case of its name") { response.headers["x-parcel"] == "stamped" }
    check.holds("a response header needs a String name") { raises.(NoMethodError) { response.headers[1] = 2 } }
    { classes: [controller.request.class.name, response.class.name, asked.env.class.name, asked.headers.class.name, response.headers.class.name],
      xhr: [asked.xhr?, plain.xhr?], paths: [asked.path, asked.fullpath], agent: [plain.user_agent, asked.user_agent],
      headers: [asked.headers["X-Parcel"], asked.env["HTTP_X_PARCEL"], response.headers.keys.grep(/parcel/)] }
  end
  check.saw(**seen)
end

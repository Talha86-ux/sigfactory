# frozen_string_literal: true

# Only the test controller and its own route handle these requests.
require_relative "../../../conformance"

Contracts::Conformance.run("controller_tests", plan: :required) do |check|
  require "action_controller/test_case"
  class SigfactoryStampsController < ActionController::Base
    self.allow_forgery_protection = false

    def index
      response.set_header("X-Stamp", "xhr") if request.xhr?
      head :no_content
    end
  end

  class SigfactoryStampsTest < ActionController::TestCase
    tests SigfactoryStampsController

    def prepare
      setup_controller_request_and_response
      @routes = ActionDispatch::Routing::RouteSet.new
      @routes.draw { match "/stamps", to: "sigfactory_stamps#index", via: :all }
    end
  end

  check.observing do
    %i[get post patch put delete head].each do |verb|
      stamp = SigfactoryStampsTest.new("index")
      stamp.prepare
      response = stamp.public_send(verb, :index, params: { label: "blue" }, session: { count: 2 },
        body: nil, flash: { notice: "sent" }, format: :json, xhr: true, as: :json)
      request = stamp.request
      check.holds("#{verb} uses its HTTP method") { request.request_method == verb.to_s.upcase && response.status == 204 }
      check.holds("#{verb} forwards the request keywords") do
        request.params["label"] == "blue" && request.session[:count] == 2 && request.flash[:notice] == "sent" &&
          request.format.json? && response.get_header("X-Stamp") == "xhr" && request.media_type == "application/json"
      end
    end
  end
end

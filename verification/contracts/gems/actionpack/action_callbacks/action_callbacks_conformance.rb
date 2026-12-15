# frozen_string_literal: true

# Dispatch a request to an invented controller using only locked gems.
# The before action must see the instance that serves the request.

require_relative "../../../conformance"

Contracts::Conformance.run("action_callbacks", on: :archives, dependencies_of: %w[actionpack]) do |check|
  require "action_controller"
  require "rack/mock"

  controller = Class.new(ActionController::Base) do
    def self.name = "ParcelController"
    before_action { @receiver = self }
    def index = head(@receiver.equal?(self) ? :ok : :bad_request)
  end
  status, _, body = check.observing { controller.action("index").call(Rack::MockRequest.env_for("/")) }
  body.close if body.respond_to?(:close)
  check.saw(before: status == 200)
end

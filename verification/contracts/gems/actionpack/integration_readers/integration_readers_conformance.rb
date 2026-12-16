# frozen_string_literal: true

# Ask a runner of our own about a session with a Rack app of our own.
# No test of the host app runs and no request goes to its routes.
require_relative "../../../conformance"

Contracts::Conformance.run("integration_readers", plan: :required) do |check|
  require "action_dispatch/testing/integration"

  runner = Class.new(ActionDispatch::IntegrationTest) do
    def app = ->(_env) { [200, { "content-type" => "text/plain" }, ["parcel"]] }
  end.new("parcel")

  answers = check.observing do
    names = %i[request response]
    check.holds("the runner answers both names") { names.all? { runner.respond_to?(_1) } }
    check.holds("a fresh session has neither value") { runner.request.nil? && runner.response.nil? }
    runner.get("/parcel")
    check.holds("the two values come from the session") do
      names.all? do |name|
        value = runner.public_send(name)
        !value.nil? && value.equal?(runner.integration_session.public_send(name))
      end
    end
    runner.reset!
    check.holds("a reset clears both values") { runner.request.nil? && runner.response.nil? }
    names.map(&:to_s)
  end
  check.saw(answers:)
end

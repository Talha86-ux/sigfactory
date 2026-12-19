# frozen_string_literal: true

# The runner forwards these names to public session methods. The gem
# declares the names on the runner, so every class that includes it, an
# integration test or a request spec group, answers them. No call here
# proves that a request has run.
require_relative "../../../contract"

module Contracts
  class IntegrationReaders < Contract
    about "A class that includes the integration runner answers requests and reads through its current session."
    after "integration"
    stands_on "actionpack", "lib/action_dispatch/testing/integration.rb" => [
      "ActionDispatch::Integration::Runner#method_missing: integration_session.public_send(method, ...).tap do",
      "ActionDispatch::Integration::Runner#respond_to_missing?: integration_session.respond_to?(method) || super",
      "ActionDispatch::Integration::Runner#integration_session: @integration_session ||= create_session(app)",
      "ActionDispatch::Integration::Runner#create_session: klass = APP_SESSIONS[app] ||= Class.new(Integration::Session) {"
    ]
    at_run_time "APP_SESSIONS and @integration_session", assumed: "the runner uses a session it creates and the route helpers leave its public methods in place"
    at_run_time "@request and @response", free: "the names exist even before a request and after reset, when both values are nil"
    assumes "a class that includes the runner does not intercept the forwarded names before it"
    observed_by "integration_readers_conformance"

    RUNNER = "ActionDispatch::Integration::Runner"
    BY = %w[method_missing respond_to_missing? integration_session create_session].map { "#{RUNNER}##{_1}" }.freeze
    NAMES = %w[request response].freeze
    SESSION = "ActionDispatch::Integration::Session"
    FORWARDED = {
      "session" => "()",
      "flash" => "()",
      "process" => "(untyped method, untyped path, ?params: untyped, ?headers: untyped, ?env: untyped, ?xhr: untyped, ?as: untyped)"
    }.freeze
    FORWARDED.each do |name, parameters|
      answers "#{RUNNER}##{name}", "#{parameters} -> untyped", by: BY, answered_by: "#{RUNNER}#method_missing",
        forwards_to: "#{SESSION}##{name}",
        untyped: "the runner passes #{name} to the current session, whose result stays untyped"
    end

    NAMES.each do |name|
      answers "#{RUNNER}##{name}", "() -> untyped", by: BY, answered_by: "#{RUNNER}#method_missing",
        reads: "ActionDispatch::Integration::Session##{name}",
        untyped: "the session has no #{name} before the first request or after reset, so the result stays untyped"
    end

# Lean holds what the conformance saw to the model: the runner
# answered each name the model declares, in order.
def self.certify(lean, report, _signatures)
  answered = report.fetch("observations").fetch("answers")
  lean.decide "agrees", lean.list(answered.map { lean.word(_1) }), about: "The runner answered each name the gem declares on it."
end

def self.write(page)
      page.observed(answers: NAMES + FORWARDED.keys)
      page.note(answers: NAMES + FORWARDED.keys)
    end

    def self.examples(probe, _report)
      methods = NAMES.to_h { [_1, "()"] }.merge(FORWARDED)
      declarations = methods.map { |name, params| "  def #{name}: #{params} -> untyped" }
      probe.with(ruby: "class ParcelTest\nend\n", rbs: (["class ParcelTest"] + declarations + ["end", ""]).join("\n"))
      (NAMES + %w[flash session]).each do |name|
        probe.accepts "test.#{name}", test: "::ParcelTest", as: "untyped"
        probe.refuses "test.#{name}(1)", test: "::ParcelTest", as: "untyped", because: "Ruby::UnexpectedPositionalArgument"
      end
      probe.accepts 'test.process(:get, "/parcel")', test: "::ParcelTest", as: "untyped"
      probe.refuses "test.process(:get)", test: "::ParcelTest", as: "untyped", because: "Ruby::InsufficientPositionalArguments"
    end
  end
end

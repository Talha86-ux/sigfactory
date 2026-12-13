# frozen_string_literal: true

require_relative "portable_parameters"

module PortableRedirects
  MARKERS = {
    "actionpack" => {
      "lib/action_controller/base.rb" => ["include Redirecting", "include Flash", "include Instrumentation"],
      "lib/action_controller/metal.rb" => ['delegate :status=, to: "@_response"', 'delegate :location=, to: "@_response"'],
      "lib/action_controller/metal/redirecting.rb" => [
        "def redirect_to(options = {}, response_options = {})", "raise AbstractController::DoubleRenderError if response_body",
        "proposed_status = _extract_redirect_to_status(options, response_options)", 'self.response_body = ""',
        "self.status        = proposed_status", "ActionDispatch::Response.rack_status_code(response_options[:status])"
      ],
      "lib/action_controller/metal/flash.rb" => ["super(options, response_options_and_flash)"],
      "lib/action_controller/metal/instrumentation.rb" => [
        'ActiveSupport::Notifications.instrument("redirect_to.action_controller", request: request) do |payload|',
        "result = super", "payload[:status]   = response.status", "result"
      ],
      "lib/action_dispatch/http/response.rb" => ["def status=(status)", "@status = Response.rack_status_code(status)"],
      "lib/action_dispatch/testing/assertions/response.rb" => [
        "def assert_redirected_to(url_options = {}, options = {}, message = nil)", "assert_response(status, message)",
        "return true if url_options === @response.location", "assert_operator redirect_expected, :===, redirect_is, message"
      ]
    },
    "activesupport" => {
      "lib/active_support/notifications.rb" => [["instrumenter.instrument(name, payload) { yield payload if block_given? }", "instrumenter.instrument(name, payload, &block)"]],
      "lib/active_support/notifications/instrumenter.rb" => ["def instrument(name, payload = {})", "yield payload if block_given?"]
    },
    "rack" => {
      "lib/rack/utils.rb" => ["def status_code(status)", "SYMBOL_TO_STATUS_CODE.fetch(status) do"],
      "lib/rack/response.rb" => ["def redirection?;         status >= 300 && status < 400;        end"]
    }
  }.freeze

  ASSERTION_MARKERS = {
    "minitest" => { "lib/minitest/assertions.rb" => ["def assert test, msg = nil", "true",
      "def assert_operator o1, op, o2 = UNDEFINED, msg = nil", "assert o1.__send__(op, o2), msg"] }
  }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing matching redirect sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources:, assertion_sources: PortableParameters.sources(lock, cache, files: ASSERTION_MARKERS) }
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:observations]
    ruby = []
    rbs = []
    expected = []
    cases = {
      controller: ["ActionController::Base", [
        ['redirect_to("/records")', "::Integer", nil],
        ['redirect_to("/records", status: :see_other)', "::Integer", nil],
        ['redirect_to("/records", { status: 307 })', "::Integer", nil],
        ['redirect_to("/records")', "::String", "Ruby::MethodBodyTypeMismatch"],
        ['redirect_to(1)', "::Integer", "Ruby::ArgumentTypeMismatch"]
      ]],
      integration: ["ActionDispatch::IntegrationTest", [
        ['assert_redirected_to("/records")', "true", nil],
        ['assert_redirected_to(/records/, status: 307)', "true", nil],
        ['assert_redirected_to("/records", { status: :ok }, "message")', "true", nil],
        ['assert_redirected_to("/records")', "::Integer", "Ruby::MethodBodyTypeMismatch"],
        ['assert_redirected_to(1)', "true", "Ruby::ArgumentTypeMismatch"]
      ]]
    }
    accepted = 0
    cases.each do |scope, (parent, calls)|
      next unless report[scope]
      header = "class RailscanRedirect#{scope.to_s.capitalize}Probe < ::#{parent}"
      ruby << header
      rbs << header
      calls.each_with_index do |(body, type, problem), index|
        ruby << "  def probe_#{index} = #{body}"
        rbs << "  def probe_#{index}: () -> #{type}"
        if problem
          expected << [ruby.size, problem]
        else
          accepted += 1
        end
      end
      ruby << "end"
      rbs << "end"
    end
    return { accepted:, rejected: 0 } if ruby.empty?
    diagnostics = Portable.measure({ "app/redirect_probe.rb" => ruby.join("\n") }, signature + rbs.join("\n"))[:diagnostics]
    raise "Unexpected redirect diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted:, rejected: expected.size }
  end

  def self.render(lock, cache, signature, output, report)
    path = File.join(output, "redirect_observations.json")
    return [signature, { unresolved: "no redirect replay" }] unless File.file?(path)
    observations = JSON.parse(File.read(path))
    return [signature, { unresolved: observations["unresolved"] }] if observations["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different redirect sources" unless observations.slice("lock", "sources", "assertion_sources") == expected

    controller = !!report[:parameters][:sources]
    integration = !!observations["assertion_sources"] && !!report[:integration][:sources]
    rbs = +""
    if controller
      rbs << <<~RBS
        class ::ActionController::Base
          type redirect_status = ::Integer | ::Symbol
          def redirect_to: (::String, ?status: redirect_status) -> ::Integer
                         | (::String, { status: redirect_status }) -> ::Integer
        end
      RBS
    end
    if integration
      rbs << <<~RBS
        class ::ActionDispatch::IntegrationTest
          type redirect_match = ::String | ::Regexp
          type redirect_status = ::Integer | ::Symbol
          def assert_redirected_to: (redirect_match, ?::String?) -> true
                                  | (redirect_match, status: redirect_status) -> true
                                  | (redirect_match, { status: redirect_status }, ?::String?) -> true
        end
      RBS
    end
    [signature + rbs, { controller:, integration:, observations:,
      assumptions: ["ordinary controller response state and Rails redirect dispatch", "standard response assertions after a request"] }]
  end
end

if $PROGRAM_NAME == __FILE__
  lock, cache = ARGV
  puts JSON.pretty_generate(PortableRedirects.plan(File.binread(lock), cache))
end

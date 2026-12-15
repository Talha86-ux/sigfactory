# frozen_string_literal: true

# The contract of the request helpers of ActionController::TestCase: each
# helper forwards its keywords to process with its own HTTP method, so it
# takes the keywords of process but method. The result stays untyped:
# process returns the test response, whose class this contract does not
# declare. README.md beside this file says what it stands on.
#
# Boundary: this file reads the locked source and the report of the test
# stage, and writes signatures. It loads no gem of the application.

require "prism"
require_relative "../../../contract"

module Contracts
  class ControllerTests < Contract
    about "The request helpers of ActionController::TestCase: get, post, patch, put, delete, and head take the keywords of process but method."
    after "integration"

    at_run_time "Mime[as]", free: "The registry chooses the request content type. It does not change the keywords accepted by process."
    at_run_time "@controller, @request and @response_klass", free: "Test setup chooses the controller, session, cookies and response class. The helpers only type the arguments and leave the result untyped."

    VERBS = %w[get post patch put delete head].freeze

    stands_on "actionpack", "lib/action_controller/test_case.rb" => [
      "class TestCase < ActiveSupport::TestCase", "module Behavior", "include Behavior",
      "ActionController::TestCase::Behavior#process: def process(action, method: \"GET\", params: nil, session: nil, body: nil, flash: {}, format: nil, xhr: false, as: nil)",
      "ActionController::TestCase::Behavior#get: def get(action, **args)",
      "ActionController::TestCase::Behavior#get: process(action, method: \"GET\", **args)",
      "ActionController::TestCase::Behavior#post: def post(action, **args)",
      "ActionController::TestCase::Behavior#post: process(action, method: \"POST\", **args)",
      "ActionController::TestCase::Behavior#patch: def patch(action, **args)",
      "ActionController::TestCase::Behavior#patch: process(action, method: \"PATCH\", **args)",
      "ActionController::TestCase::Behavior#put: def put(action, **args)",
      "ActionController::TestCase::Behavior#put: process(action, method: \"PUT\", **args)",
      "ActionController::TestCase::Behavior#delete: def delete(action, **args)",
      "ActionController::TestCase::Behavior#delete: process(action, method: \"DELETE\", **args)",
      "ActionController::TestCase::Behavior#head: def head(action, **args)",
      "ActionController::TestCase::Behavior#head: process(action, method: \"HEAD\", **args)"
    ]
    observed_by "controller_tests_conformance"
    assumes "standard Rails controller test case", "normal returns for standard request values"

    # The value each keyword takes, a hypothesis from the arguments tests
    # write, as in the integration contract.
    KEYWORDS = {
      "params" => "request_params", "session" => "::Hash[::String | ::Symbol, untyped]?", "body" => "::String?",
      "flash" => "::Hash[::String | ::Symbol, untyped]", "format" => "(::Symbol | ::String)?", "xhr" => "bool", "as" => "::Symbol?"
    }.freeze

    # The keywords of the locked process, read from its marker line.
    def self.process_keywords
      markers = premises.fetch("actionpack").fetch("lib/action_controller/test_case.rb")
      line = markers.find { _1.start_with?("ActionController::TestCase::Behavior#process: ") }
      node = Prism.parse("#{line.split(': ', 2).last}\nend").value.statements.body.first
      node.parameters.keywords.map { _1.name.to_s }
    end

    def self.write(page)
      classes = (page.report.dig(:contracts, :assertions, :classes) || []).select { _1[:parent] == "ActionController::TestCase" }
      page.stop("no controller test subclasses") if classes.empty?
      page.observed
      keywords = process_keywords - ["method"]
      raise "Unexpected process keywords #{keywords}" unless keywords == KEYWORDS.keys
      arguments = KEYWORDS.map { "?#{_1}: #{_2}" }.join(", ")
      page.add(<<~RBS)
        class ::ActionController::TestCase
          type request_value = ::String | ::Integer | ::Float | bool | nil | ::Array[request_value] | ::Hash[::String | ::Symbol, request_value]
          type request_params = ::Hash[::String | ::Symbol, request_value] | nil
      RBS
      VERBS.each { page.add("  def #{_1}: (::Symbol | ::String, #{arguments}) -> untyped\n") }
      page.add("end\n")
      page.note(classes: classes.size, process: process_keywords)
    end

    def self.examples(probe, _report)
      probe.inherits "::ActionController::TestCase"
      probe.accepts 'get(:index, params: { names: ["new"] })', as: "untyped"
      probe.accepts 'post("create", params: { item: { flag: true } }, as: :json, xhr: true)', as: "untyped"
      probe.refuses "get(:index, params: 1)", as: "untyped", because: "Ruby::ArgumentTypeMismatch"
      probe.refuses "get(:index, headers: nil)", as: "untyped", because: "Ruby::UnexpectedKeywordArgument"
    end

    def self.certify(lean, report, signatures)
      process = report.fetch("process")
      VERBS.each do |verb|
        # The shape around the keywords: one overload of each helper.
        member = signatures.methods("ActionController::TestCase", verb.to_sym).last or raise "Missing #{verb}"
        raise "Unexpected #{verb} overloads" unless member.overloads.one?
        written = member.overloads.first.method_type.type.optional_keywords.keys.map(&:to_s)
        lean.decide "checkHelper", lean.words(process), lean.words(written),
          about: "#{verb} takes the keywords of the locked process but method."
      end
    end
  end
end

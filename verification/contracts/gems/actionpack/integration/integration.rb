# frozen_string_literal: true

# The contract of an integration test's requests and assertions: get and
# post take the keywords of the locked Session#process and return the
# status, assert_response returns true, and assert_select returns the
# matched node set, or nil for a selection of no body. The test also
# answers the path helpers of the application's routes. README.md beside
# this file says what it stands on.
#
# Boundary: this file reads the locked source, the report of the test and
# route stages, and what the conformance saw, and writes signatures. It
# loads no gem; integration_conformance.rb runs the session in the
# target's bundle.

require "prism"
require_relative "../../../contract"
require_relative "../../../../web/portable_application"
require_relative "../routes/route_shapes"

module Contracts
  class Integration < Contract
    about "An integration test's get, post, assert_response, and assert_select, and the path helpers of the application's routes."
    # After the routes contract, whose helpers it gives the test.
    after "routes"

    at_run_time "ActionDispatch::Integration::Runner::APP_SESSIONS", assumed: "The cached session class belongs to this application and includes the helpers of its route set."
    at_run_time "RequestEncoder.encoder(as) and Mime", free: "The encoder and MIME registry change request data and headers. The normal result of process is the response status."
    at_run_time "Rack::Request::DEFAULT_PORTS", free: "The scheme and port change the request host without changing the type of its status."
    at_run_time "host, https?, remote_addr and accept", free: "The session supplies request defaults. The contract does not predict which status the server sends."
    at_run_time "@app, @after_request and the cookie jar", assumed: "The test session calls a Rack application and its hooks keep the response and cookie protocol."
    at_run_time "@response and RESPONSE_PREDICATES", assumed: "The response is the one copied from the session and each named predicate tests that response."
    at_run_time "@selected, @root, @selector, @values and @tests", assumed: "Nested assertions search the selected nodes of the current document with the tests built from the selector arguments."
    at_run_time "HTMLSelector::NO_STRIP", free: "The list controls whitespace matching. It does not change the class of the selected nodes."

    # get and post forward their keywords to Session#process, so the
    # helpers take the keywords the locked process takes, whatever the
    # version. The block reads them from the locked file: each keyword
    # optional, after the two positional parameters method and path.
    stands_on "actionpack", "lib/action_dispatch/testing/integration.rb" => [
      "def get(path, **args)", "process(:get, path, **args)",
      "def post(path, **args)", "process(:post, path, **args)",
      "response = _mock_session.last_response", "response.status", "if env.present?",
      "include ActionDispatch::Assertions", "include Integration::Runner", "include Behavior",
      ['result = integration_session.#{method}(...)', "result = integration_session.get(...)"],
      ['result = integration_session.#{method}(...)', "result = integration_session.post(...)"], "result",
      "include app.routes.url_helpers", "integration_session.public_send(method, ...).tap do"
    ] do |source|
      keywords = process_keywords(source)
      keywords ? { process_keywords: keywords } : {}
    end
    stands_on "actionpack",
      "lib/action_dispatch/testing/assertions.rb" => ["include ResponseAssertions", "include Rails::Dom::Testing::Assertions"],
      "lib/action_dispatch/testing/assertions/response.rb" => ["def assert_response(type, message = nil)",
        "assert @response.public_send(RESPONSE_PREDICATES[type]), message",
        "assert_equal AssertionResponse.new(type).code, @response.response_code, message"]
    stands_on "rails-dom-testing",
      "lib/rails/dom/testing/assertions.rb" => ["include SelectorAssertions"],
      "lib/rails/dom/testing/assertions/selector_assertions.rb" => [
        "alias_method :assert_select, :assert_dom", "dom_assertions(selector, &block)",
        "private def dom_assertions(selector, &block)", "if selector.selecting_no_body?", "return",
        "selector.select.tap do |matches|", "nest_selection(matches, &block) unless matches.empty?"
      ],
      "lib/rails/dom/testing/assertions/selector_assertions/html_selector.rb" => [
        "def selecting_no_body? # :nodoc:", '@selector == "body" && @tests[:count] == 0',
        "filter @root.css(@selector, context)", "Nokogiri::XML::NodeSet.new(matches.document, remaining)",
        "when Hash", "comparisons = comparator", "@strict = comparisons[:strict]", "when String, Regexp", "when Integer",
        "when Range", "when FalseClass", "when NilClass, TrueClass"
      ]
    stands_on "rack-test", "lib/rack/test.rb" => ["status, headers, body = @app.call(env).to_a",
      "@last_response = MockResponse.new(status, headers, body, env['rack.errors'].flush)"]
    stands_on "rack",
      "lib/rack/mock_response.rb" => ["class MockResponse < Rack::Response", "super(body, status, headers)"],
      "lib/rack/response.rb" => ["@status = status.to_i"]
    derives "the keywords of ActionDispatch::Integration::Session#process, read from the locked method"
    # It runs requests and assertions against a Rack lambda in the
    # target's bundle, which loads the locked Nokogiri whose methods the
    # contract declares.
    observed_by "integration_conformance", on: :target
    # Lean decides on the route helpers it writes with the checker of the
    # routes model, which the certificate imports.
    certifies_with "routes"
    assumes "standard Rails integration session and response assertions", "the Rack application exposes the app's RouteSet",
      "normal returns for standard request values and ordinary CSS selectors"

    INTEGRATION = "lib/action_dispatch/testing/integration.rb"
    # The value each keyword of process takes. A keyword the locked method
    # has and this list lacks stays untyped.
    KEYWORD_TYPES = {
      "params" => "request_params", "headers" => "::Hash[::String, ::String]?", "env" => "::Hash[untyped, untyped]?",
      "xhr" => "bool", "as" => "::Symbol?", "query" => "request_params", "body" => "request_params"
    }.freeze
    # What the conformance's requests and selections returned.
    OBSERVED = {
      get: 202, post: 201, response: true, symbolic: true,
      selection_classes: ["Nokogiri::XML::NodeSet"] * 4, zero_body_class: "NilClass"
    }.freeze
    # The return of each method as the certificate decodes it, and the
    # operation of the Lean model it is.
    KINDS = { "::Integer" => ".integer", "true" => ".success", "nil" => ".nil", "::Nokogiri::XML::NodeSet" => ".nodes" }.freeze
    OPERATIONS = { get: ".request", post: ".request", assert_response: ".responseAssertion", assert_select: ".selection" }.freeze

    # The keywords of Session#process in the locked source, or nil when the
    # method has another shape.
    def self.process_keywords(source)
      session = Prism.parse(source).value.breadth_first_search { _1.is_a?(Prism::ClassNode) && _1.name == :Session }
      process = session&.body&.body&.find { _1.is_a?(Prism::DefNode) && _1.name == :process && !_1.receiver }
      parameters = process&.parameters
      return unless parameters && parameters.requireds.map(&:name) == %i[method path] && parameters.optionals.empty? &&
        parameters.rest.nil? && parameters.posts.empty? && parameters.keyword_rest.nil? && parameters.block.nil? &&
        parameters.keywords.all?(Prism::OptionalKeywordParameterNode)
      parameters.keywords.map { _1.name.to_s }
    end

    def self.write(page)
      classes = (page.report.dig(:contracts, :assertions, :classes) || []).select { _1[:parent] == "ActionDispatch::IntegrationTest" }
      page.stop("no integration test subclasses") if classes.empty?
      keywords = page.sources.fetch(INTEGRATION)[:process_keywords]
      page.stop("Session#process of another shape") unless keywords
      seen = page.observed(**OBSERVED)
      request = keywords.map { "?#{_1}: #{KEYWORD_TYPES.fetch(_1, 'untyped')}" }.join(", ")
      # Nokogiri and its node set are declared with every public method the
      # locked Nokogiri answers, untyped, so the declaration refuses none.
      page.add("module ::Nokogiri\n#{PortableApplication.untyped(seen.fetch('nokogiri'), [], 'self.')}  module XML\n    class NodeSet\n" \
        "#{PortableApplication.untyped(seen.fetch('node_set'), []).gsub(/^/, '    ')}    end\n  end\nend\n")
      # assert_select takes its comparisons as a trailing Hash, read by key;
      # it ignores any other key, so the keyword overload accepts the rest.
      page.add(<<~RBS)
        class ::ActionDispatch::IntegrationTest
          type request_value = ::String | ::Integer | ::Float | bool | nil | ::Array[request_value] | ::Hash[::String | ::Symbol, request_value]
          type request_params = ::String | ::Hash[::String | ::Symbol, request_value] | nil
          type selector_match = ::Integer | ::String | ::Regexp | ::Range[::Integer] | bool | nil
          def get: (::String, #{request}) -> ::Integer
          def post: (::String, #{request}) -> ::Integer
          def assert_response: (::Integer | ::Symbol, ?::String?) -> true
          def assert_select: (::String, ?selector_match, ?::String?) ?{ (::Nokogiri::XML::NodeSet) -> void } -> ::Nokogiri::XML::NodeSet?
                    | (::String, ?text: ::String | ::Regexp, ?html: ::String | ::Regexp, ?count: ::Integer, ?minimum: ::Integer, ?maximum: ::Integer, ?strict: bool, **untyped) ?{ (::Nokogiri::XML::NodeSet) -> void } -> ::Nokogiri::XML::NodeSet?
      RBS
      routes = page.report[:contracts].fetch(:routes)
      helpers = routes.fetch(:helpers, [])
      helpers.each { page.add("  def #{_1.fetch('name')}: #{RouteShapes.overloads(_1).join("\n           | ")}\n") }
      page.add(PortableApplication.untyped(routes.fetch(:untyped_helpers, []), []))
      page.add("end\n")
      # What certify reads of each helper, so the certificate reads no
      # report of another contract.
      route_helpers = helpers.map { |row| %w[name required format_segment query_keys].to_h { [_1, row.fetch(_1)] } }
      page.note(classes:, process_keywords: keywords, inherited_paths: helpers.size, route_helpers:)
    end

    def self.examples(probe, _report)
      probe.inherits "::ActionDispatch::IntegrationTest"
      probe.accepts 'get("/items", params: { names: ["new"] })', as: "::Integer"
      probe.accepts 'post("/items", params: { flag: true }, as: :json)', as: "::Integer"
      probe.accepts "assert_response(:success)", as: "true"
      probe.accepts 'assert_select("b", 1)', as: "::Nokogiri::XML::NodeSet?"
      probe.accepts 'assert_select("body", 0)', as: "::Nokogiri::XML::NodeSet?"
      probe.accepts 'assert_select("b", text: /a/, count: 1)', as: "::Nokogiri::XML::NodeSet?"
      probe.refuses 'assert_select("body", 0)', as: "::Nokogiri::XML::NodeSet"
      probe.refuses 'get("/items")', as: "::String"
      probe.refuses 'assert_select("b", :invalid)', as: "::Nokogiri::XML::NodeSet?", because: "Ruby::ArgumentTypeMismatch"
    end

    def self.certify(lean, report, signatures)
      OPERATIONS.each do |name, operation|
        written = signatures.methods("ActionDispatch::IntegrationTest", name)
        raise "Unexpected integration overloads of #{name}" unless written.one?
        # Each overload, positional or keyword, must return what the model admits.
        written.first.overloads.each do |overload|
          lean.decide "covers", operation, kinds(overload.method_type.type.return_type),
            about: "What #{name} returns, against what the model says it returns."
        end
      end
      # Each route helper the test answers has the shapes the routes model
      # gives its route, as on a controller.
      report.fetch("route_helpers", []).each do |row|
        declarations = signatures.methods("ActionDispatch::IntegrationTest", row.fetch("name"), kind: :instance)
        raise "Duplicate route declarations" unless declarations.one?
        query = row.fetch("query_keys")
        actual = declarations.first.overloads.map { RouteShapes.shape(_1.method_type, query, row.fetch("required")) }
        lean.decide lean.of("routes", "sameCases"),
          "(#{lean.of('routes', 'shapes')} #{RouteShapes.helper(row)} #{RouteShapes.names(query)})", "[#{actual.join(', ')}]",
          about: "#{row.fetch('name')} on ActionDispatch::IntegrationTest has the shapes of its route."
      end
    end

    # The kinds of a return type, as the Lean model names them.
    def self.kinds(type)
      alternatives = case type
                     when RBS::Types::Optional then [type.type.to_s, "nil"]
                     when RBS::Types::Union then type.types.map(&:to_s)
                     else [type.to_s]
                     end
      "[#{alternatives.map { KINDS.fetch(_1) }.join(', ')}]"
    end
  end
end

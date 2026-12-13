# frozen_string_literal: true

require_relative "../web/portable_parameters"
require_relative "../web/portable_routes"

module PortableIntegration
  MARKERS = {
    "actionpack" => {
      "lib/action_dispatch/testing/integration.rb" => [
        "def get(path, **args)", "process(:get, path, **args)",
        "def post(path, **args)", "process(:post, path, **args)",
        "def process(method, path, params: nil, headers: nil, env: nil, xhr: false, as: nil)",
        "response = _mock_session.last_response", "response.status",
        "include ActionDispatch::Assertions", "include Integration::Runner", "include Behavior",
        'result = integration_session.#{method}(...)', "result",
        "include app.routes.url_helpers", "integration_session.public_send(method, ...).tap do"
      ],
      "lib/action_dispatch/testing/assertions.rb" => ["include ResponseAssertions", "include Rails::Dom::Testing::Assertions"],
      "lib/action_dispatch/testing/assertions/response.rb" => ["def assert_response(type, message = nil)", "assert @response.public_send(RESPONSE_PREDICATES[type]), message",
        "assert_equal AssertionResponse.new(type).code, @response.response_code, message"]
    },
    "rails-dom-testing" => {
      "lib/rails/dom/testing/assertions.rb" => ["include SelectorAssertions"],
      "lib/rails/dom/testing/assertions/selector_assertions.rb" => [
        "alias_method :assert_select, :assert_dom", "dom_assertions(selector, &block)",
        "private def dom_assertions(selector, &block)", "if selector.selecting_no_body?", "return",
        "selector.select.tap do |matches|", "nest_selection(matches, &block) unless matches.empty?"
      ],
      "lib/rails/dom/testing/assertions/selector_assertions/html_selector.rb" => [
        "def selecting_no_body? # :nodoc:", '@selector == "body" && @tests[:count] == 0',
        "filter @root.css(@selector, context)", "Nokogiri::XML::NodeSet.new(matches.document, remaining)",
        "when String, Regexp", "when Integer", "when Range", "when FalseClass", "when NilClass, TrueClass"
      ]
    },
    "rack-test" => {
      "lib/rack/test.rb" => ["status, headers, body = @app.call(env).to_a",
        "@last_response = MockResponse.new(status, headers, body, env['rack.errors'].flush)"]
    },
    "rack" => {
      "lib/rack/mock_response.rb" => ["class MockResponse < Rack::Response", "super(body, status, headers)"],
      "lib/rack/response.rb" => ["@status = status.to_i"]
    }
  }.freeze

  def self.evidence(lock, cache)
    PortableParameters.sources(lock, cache, files: MARKERS)
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:sources]
    ruby = <<~RUBY
      class RailscanIntegrationProbe < ActionDispatch::IntegrationTest
        def status = get("/items", params: { names: ["new"] })
        def action = post("/items", params: { flag: true }, as: :json)
        def checked = assert_response(:success)
        def nodes = assert_select("b", 1)
        def missing = assert_select("body", 0)
        def wrong_nodes = assert_select("body", 0)
        def wrong_status = get("/items")
        def wrong_argument = assert_select("b", :invalid)
      end
    RUBY
    rbs = <<~RBS
      class RailscanIntegrationProbe < ::ActionDispatch::IntegrationTest
        def status: () -> ::Integer
        def action: () -> ::Integer
        def checked: () -> true
        def nodes: () -> ::Nokogiri::XML::NodeSet?
        def missing: () -> ::Nokogiri::XML::NodeSet?
        def wrong_nodes: () -> ::Nokogiri::XML::NodeSet
        def wrong_status: () -> ::String
        def wrong_argument: () -> ::Nokogiri::XML::NodeSet?
      end
    RBS
    diagnostics = Portable.measure({ "app/integration_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[7, "Ruby::MethodBodyTypeMismatch"], [8, "Ruby::MethodBodyTypeMismatch"], [9, "Ruby::ArgumentTypeMismatch"]]
    raise "Unexpected integration probe diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 5, rejected: expected.size }
  end

  def self.render(lock, cache, text, assertions, routes)
    classes = assertions.fetch(:classes).select { _1[:parent] == "ActionDispatch::IntegrationTest" }
    return [text, { unresolved: "no integration test subclasses" }] if classes.empty?
    sources = evidence(lock, cache)
    return [text, { unresolved: "missing matching integration test sources" }] unless sources
    rbs = +<<~RBS
      module ::Nokogiri
        module XML
          class NodeSet
          end
        end
      end
      class ::ActionDispatch::IntegrationTest
        type request_value = ::String | ::Integer | ::Float | bool | nil | ::Array[request_value] | ::Hash[::String | ::Symbol, request_value]
        type request_params = ::String | ::Hash[::String | ::Symbol, request_value] | nil
        type selector_match = ::Integer | ::String | ::Regexp | ::Range[::Integer] | bool | nil
        def get: (::String, ?params: request_params, ?headers: ::Hash[::String, ::String]?, ?xhr: bool, ?as: ::Symbol?) -> ::Integer
        def post: (::String, ?params: request_params, ?headers: ::Hash[::String, ::String]?, ?xhr: bool, ?as: ::Symbol?) -> ::Integer
        def assert_response: (::Integer | ::Symbol, ?::String?) -> true
        def assert_select: (::String, ?selector_match, ?::String?) ?{ (::Nokogiri::XML::NodeSet) -> void } -> ::Nokogiri::XML::NodeSet?
    RBS
    helpers = routes.fetch(:helpers, [])
    helpers.each do |helper|
      rbs << "  def #{helper.fetch('name')}: #{PortableRoutes.overloads(helper).join("\n           | ")}\n"
    end
    rbs << "end\n"
    [text + rbs, { classes:, sources:, inherited_paths: helpers.size,
      assumptions: ["standard Rails integration session and response assertions", "the Rack application exposes the app's RouteSet",
        "normal returns for standard request values and ordinary CSS selectors"] }]
  end
end

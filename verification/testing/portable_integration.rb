# frozen_string_literal: true

require_relative "../web/portable_parameters"
require_relative "../web/portable_routes"
require_relative "../web/portable_application"
require "json"
require "prism"

module PortableIntegration
  # The conformance runs requests and assertions against a Rack lambda.
  OBSERVED_BY = %w[integration_conformance].freeze

  INTEGRATION = "lib/action_dispatch/testing/integration.rb"
  # get and post forward their keywords to Session#process, so the helpers
  # take the keywords the locked process takes, whatever the version.
  DERIVED_PREMISES = ["the keywords of ActionDispatch::Integration::Session#process, read from the locked method"].freeze
  # The value each keyword of process takes. A keyword the locked method
  # has and this list lacks stays untyped.
  KEYWORD_TYPES = {
    "params" => "request_params", "headers" => "::Hash[::String, ::String]?", "env" => "::Hash[untyped, untyped]?",
    "xhr" => "bool", "as" => "::Symbol?", "query" => "request_params", "body" => "request_params"
  }.freeze

  MARKERS = {
    "actionpack" => {
      "lib/action_dispatch/testing/integration.rb" => [
        "def get(path, **args)", "process(:get, path, **args)",
        "def post(path, **args)", "process(:post, path, **args)",

        "response = _mock_session.last_response", "response.status", "if env.present?",
        "include ActionDispatch::Assertions", "include Integration::Runner", "include Behavior",
        ['result = integration_session.#{method}(...)', "result = integration_session.get(...)"],
        ['result = integration_session.#{method}(...)', "result = integration_session.post(...)"], "result",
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
        "when Hash", "comparisons = comparator", "@strict = comparisons[:strict]", "when String, Regexp", "when Integer", "when Range", "when FalseClass", "when NilClass, TrueClass"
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

  # The keywords of Session#process in the locked actionpack, each optional,
  # after the two positional parameters method and path. Nil when the method
  # has another shape.
  def self.process_keywords(lock, cache)
    gem = Inventory.packages(lock, cache).find { _1[:name] == "actionpack" }
    return unless gem && gem[:sha256]
    keywords = nil
    Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
      next unless path == INTEGRATION
      session = Prism.parse(entry.read).value.breadth_first_search { _1.is_a?(Prism::ClassNode) && _1.name == :Session }
      process = session&.body&.body&.find { _1.is_a?(Prism::DefNode) && _1.name == :process && !_1.receiver }
      parameters = process&.parameters
      next unless parameters && parameters.requireds.map(&:name) == %i[method path] && parameters.optionals.empty? &&
        parameters.rest.nil? && parameters.posts.empty? && parameters.keyword_rest.nil? && parameters.block.nil? &&
        parameters.keywords.all?(Prism::OptionalKeywordParameterNode)
      keywords = parameters.keywords.map { _1.name.to_s }
    end
    keywords
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:sources]
    ruby = <<~RUBY
      class SigfactoryIntegrationProbe < ActionDispatch::IntegrationTest
        def status = get("/items", params: { names: ["new"] })
        def action = post("/items", params: { flag: true }, as: :json)
        def checked = assert_response(:success)
        def nodes = assert_select("b", 1)
        def missing = assert_select("body", 0)
        def wrong_nodes = assert_select("body", 0)
        def wrong_status = get("/items")
        def wrong_argument = assert_select("b", :invalid)
        def counted = assert_select("b", text: /a/, count: 1)
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryIntegrationProbe < ::ActionDispatch::IntegrationTest
        def status: () -> ::Integer
        def action: () -> ::Integer
        def checked: () -> true
        def nodes: () -> ::Nokogiri::XML::NodeSet?
        def missing: () -> ::Nokogiri::XML::NodeSet?
        def wrong_nodes: () -> ::Nokogiri::XML::NodeSet
        def wrong_status: () -> ::String
        def wrong_argument: () -> ::Nokogiri::XML::NodeSet?
        def counted: () -> ::Nokogiri::XML::NodeSet?
      end
    RBS
    diagnostics = Portable.measure({ "app/integration_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[7, "Ruby::MethodBodyTypeMismatch"], [8, "Ruby::MethodBodyTypeMismatch"], [9, "Ruby::ArgumentTypeMismatch"]]
    raise "Unexpected integration probe diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 6, rejected: expected.size }
  end

  def self.render(lock, cache, text, output, assertions, routes)
    classes = assertions.fetch(:classes).select { _1[:parent] == "ActionDispatch::IntegrationTest" }
    return [text, { unresolved: "no integration test subclasses" }] if classes.empty?
    sources = evidence(lock, cache)
    return [text, { unresolved: "missing matching integration test sources" }] unless sources
    observation_path = File.join(output, "nokogiri_observations.json")
    return [text, { unresolved: "no Nokogiri conformance" }] unless File.file?(observation_path)
    nokogiri = JSON.parse(File.read(observation_path))
    return [text, { unresolved: nokogiri["unresolved"] }] if nokogiri["unresolved"]
    keywords = process_keywords(lock, cache)
    return [text, { unresolved: "Session#process of another shape" }] unless keywords
    request = keywords.map { "?#{_1}: #{KEYWORD_TYPES.fetch(_1, 'untyped')}" }.join(", ")
    # Nokogiri and its node set are declared with every public method the
    # locked Nokogiri answers, untyped, so the declaration refuses none.
    rbs = +"module ::Nokogiri\n#{PortableApplication.untyped(nokogiri.fetch('nokogiri'), [], 'self.')}  module XML\n    class NodeSet\n" \
      "#{PortableApplication.untyped(nokogiri.fetch('node_set'), []).gsub(/^/, '    ')}    end\n  end\nend\n"
    # assert_select takes its comparisons as a trailing Hash, read by key;
    # it ignores any other key, so the keyword overload accepts the rest.
    rbs << <<~RBS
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
    helpers = routes.fetch(:helpers, [])
    helpers.each do |helper|
      rbs << "  def #{helper.fetch('name')}: #{PortableRoutes.overloads(helper).join("\n           | ")}\n"
    end
    rbs << PortableApplication.untyped(routes.fetch(:untyped_helpers, []), [])
    rbs << "end\n"
    [text + rbs, { classes:, sources:, process_keywords: keywords, inherited_paths: helpers.size,
      assumptions: ["standard Rails integration session and response assertions", "the Rack application exposes the app's RouteSet",
        "normal returns for standard request values and ordinary CSS selectors"] }]
  end
end

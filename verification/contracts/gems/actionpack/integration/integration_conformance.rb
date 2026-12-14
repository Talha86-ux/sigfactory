# frozen_string_literal: true

# Runs an integration test's requests and assertions against a Rack lambda
# that exposes a route set of its own, in the target's bundle, with no
# application. It hands the contract what the requests and selections
# returned, and the public methods of Nokogiri and of its node set, which
# the contract declares untyped. The target's bundle loads the locked
# Nokogiri, so the list is that version's, and no version check is needed.

require_relative "../../../conformance"

Contracts::Conformance.run("integration", application: false, plan: :required) do |check|
  # The lists are Nokogiri's own methods, so they are read before anything
  # else is loaded: Active Support adds methods to Enumerable, which a node
  # set includes, and those are not Nokogiri's to declare.
  raise "Active Support was loaded before Nokogiri's methods were listed" if defined?(ActiveSupport)
  require "nokogiri"
  names = ->(list) { list.map(&:to_s).uniq.sort }
  node_set = names.(Nokogiri::XML::NodeSet.public_instance_methods - Object.public_instance_methods)
  nokogiri = names.(Nokogiri.singleton_class.public_instance_methods - Module.public_instance_methods)

  require "active_support"
  require "active_support/test_case"
  require "action_controller"
  require "action_dispatch/testing/integration"

  raises = lambda do |klass, &block|
    block.call
    false
  rescue klass
    true
  end
  routes = ActionDispatch::Routing::RouteSet.new
  routes.draw { get "/records/:id", to: ->(_) { [202, { "content-type" => "text/html" }, ["<b>Ready</b>"]] }, as: :record }
  rack = Struct.new(:routes) do
    def call(env)
      status = env.fetch("REQUEST_METHOD") == "POST" ? 201 : 202
      [status, { "content-type" => "text/html" }, ["<main><b>Ready</b></main>"]]
    end
  end.new(routes)
  klass = Class.new(ActionDispatch::IntegrationTest)
  klass.app = rack
  test = klass.new("synthetic_response")

  seen = check.observing do
    path = test.record_path(id: "tag", format: :json)
    check.holds("the test answers the path helper of the app's routes") { path == "/records/tag.json" }
    get = test.get(path, params: { status: ["new", "ready"] })
    post = test.post(path, params: { status: "ready" }, as: :json)
    check.holds("get and post return the status as an Integer") { [get, post].all?(Integer) }
    response = test.assert_response(201)
    symbolic = test.assert_response(:success)
    text = test.assert_select("b", "Ready")
    count = test.assert_select("b", 1)
    block_input = nil
    regexp = test.assert_select("b", /Ready/) { |nodes| block_input = nodes }
    empty = test.assert_select("p", 0)
    no_body = test.assert_select("body", 0)
    check.holds("a selection with a block yields the nodes it returns") { regexp.equal?(block_input) }
    check.holds("a selection of no match returns an empty node set") { empty.empty? }
    check.holds("a failed count raises an assertion") { raises.(Minitest::Assertion) { test.assert_select("b", 2) } }
    check.holds("a symbol where a match goes raises") { raises.(ArgumentError) { test.assert_select("b", :invalid) } }
    check.holds("a keyword process does not take raises") { raises.(ArgumentError) { test.get(path, unknown: 1) } }
    { get:, post:, response:, symbolic:, selection_classes: [text, count, regexp, empty].map { _1.class.name },
      zero_body_class: no_body.class.name }
  end
  check.saw(**seen, node_set:, nokogiri:)
end

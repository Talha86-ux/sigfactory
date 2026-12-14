# frozen_string_literal: true

# Draws the routes of the application of the run in a fresh route set and
# observes each named path helper: its path keys, its format, the query
# keys that the application passes it, and that it answers the same where
# a module includes the helpers. Then it calls a named route where an
# application does: in a view, in a controller test, and in a system test,
# and Active Record's own to_param, which a helper calls on a record. It
# reads and writes no database: the tests run with no fixtures and no
# transaction, and to_param runs on a class that holds Active Record's
# Integration module alone.

require "json"
require "uri"
require_relative "../../../conformance"

module RoutesConformance
  PathParameter = Struct.new(:to_param)

  def self.rejects?(helpers, method, arguments)
    helpers.public_send(method, *arguments)
    false
  rescue ActionController::UrlGenerationError
    true
  end

  def self.apply(mapper, row)
    case row.fetch("operation")
    when "root" then mapper.root(row.fetch("target"))
    when "get" then mapper.get(row.fetch("path"), to: row.fetch("target"), as: row.fetch("name").to_sym)
    when "resources", "resource"
      name = row.fetch("name").to_sym
      options = row.fetch("options").transform_keys(&:to_sym)
      options[:only] = options.fetch(:only).map(&:to_sym)
      nested = row.fetch("nested")
      if nested.empty?
        mapper.public_send(row.fetch("operation"), name, **options)
      else
        mapper.public_send(row.fetch("operation"), name, **options) do
          nested.each { RoutesConformance.apply(mapper, _1) }
        end
      end
    when "member"
      mapper.member { row.fetch("nested").each { RoutesConformance.apply(mapper, _1) } }
    when "post"
      mapper.post(row.fetch("name").to_sym)
    else
      raise "Unexpected route operation"
    end
  end

  def self.observe_helper(helpers, method, required, format_segment)
    ids = required.each_index.map { "marker-#{_1}" }
    path = helpers.public_send(method, *ids)
    raise "Invalid route result" unless path.is_a?(String) && path.start_with?("/") && ids.all? { path.include?(_1) }

    keywords = required.zip(ids).to_h
    if required.any?
      object_path = helpers.public_send(method, *ids.map { PathParameter.new(_1) })
      raise "Object parameter changed the path" unless object_path == path
      raise "Missing route arguments were accepted" unless rejects?(helpers, method, [])
      raise "Nil route parameter was accepted" unless rejects?(helpers, method, [PathParameter.new(nil), *ids.drop(1)])
      raise "Missing route keywords were accepted" unless rejects?(helpers, method, [{ format: :json }])
      raise "Keyword path parameters changed the path" unless helpers.public_send(method, **keywords) == path
    end
    with_format = format_segment ? "#{path}.json" : "#{path}?format=json"
    with_positional_format = format_segment ? "#{path}.json" : path
    calls = [
      [[*ids, "json"], with_positional_format],
      [[*ids, :json], with_positional_format],
      [[*ids, nil], path],
      [[*ids, { format: :json }], with_format],
      [[*ids, { format: nil }], path],
      [[*ids, { anchor: "note" }], "#{path}#note"],
      [[keywords.merge(format: :json, anchor: "note")], "#{with_format}#note"]
    ]
    calls.each do |arguments, expected|
      raise "Changed route format or option behavior" unless helpers.public_send(method, *arguments) == expected
    end
    { name: method, required:, format_segment:, path:, parameter_probes: required.any?, option_probes: calls.size }
  end

  def self.query_matches?(helpers, method, positional, keyword, path, query)
    uri = URI.parse(helpers.public_send(method, *positional, **keyword))
    return false unless uri.path == path && !uri.host && !uri.scheme
    URI.decode_www_form(uri.query.to_s).sort == query.sort && uri.fragment == keyword[:anchor]
  rescue URI::InvalidURIError, ActionController::UrlGenerationError, ArgumentError
    false
  end

  def self.query_options(helpers, row, keys)
    return { query_keys: [], unresolved_query_keys: {} } if keys.empty?
    method = row.fetch(:name)
    required = row.fetch(:required)
    ids = required.each_index.map { "marker-#{_1}" }
    path = row.fetch(:path)
    unresolved = {}
    approved = keys.sort.select do |key|
      symbol = key.to_sym
      if required.include?(symbol)
        unresolved[key] = "required path key"
      elsif ActionDispatch::Routing::RouteSet::RESERVED_OPTIONS.include?(symbol)
        unresolved[key] = "reserved Rails option"
      elsif ["query &/?= + é", ""].all? { query_matches?(helpers, method, ids, { symbol => _1 }, path, [[key, _1]]) }
        next true
      else
        unresolved[key] = "not reproduced as a query key"
      end
      false
    end
    values = approved.to_h { |key| [key, "marker + #{key}"] }
    keywords = values.transform_keys(&:to_sym)
    with_format = row.fetch(:format_segment) ? "#{path}.json" : path
    format_query = row.fetch(:format_segment) ? {} : { "format" => "json" }
    options = keywords.merge(format: :json, anchor: "note")
    if approved.any? && !(query_matches?(helpers, method, ids, options, with_format, values.merge(format_query).to_a) &&
        query_matches?(helpers, method, [], required.zip(ids).to_h.merge(options), with_format, values.merge(format_query).to_a))
      approved.each { unresolved[_1] = "combined options were not reproduced" }
      approved = []
    end
    { query_keys: approved, unresolved_query_keys: unresolved }
  end

  # What the routes give, from the answer of the contract's question about
  # config/routes.rb and the keywords that the application passes.
  def self.observe(asked, candidates)
    body = asked["body"]
    rows = asked["rows"]
    irregular = rows&.any? do |row|
      row.fetch("operation") == "resources" && row.fetch("name").singularize != row.fetch("name").delete_suffix("s")
    end
    return { unresolved: "resource name uses an irregular singular" } if irregular

    routes = ActionDispatch::Routing::RouteSet.new
    if rows
      routes.draw do
        mapper = self
        rows.each { RoutesConformance.apply(mapper, _1) }
      end
    else
      if (name = body["application"]) && Rails.application.class.name != name
        return { unresolved: "routes drawn on another application" }
      end
      body.fetch("requires", []).each { require _1 }
      # The app's own draw block, run in a fresh route set: the helpers come
      # from Rails itself, not from rules that derive them.
      # A draw block that names the app's own constants, such as a model's
      # format in a constraint, needs that app booted, and the shop is not it.
      begin
        routes.draw { instance_eval(body.fetch("text"), "config/routes.rb", body.fetch("line")) }
      rescue NameError => e
        raise if e.is_a?(NoMethodError)
        return { unresolved: "the draw block names #{e.name}, which needs the booted app" }
      end
    end
    helpers = routes.url_helpers
    included = Class.new { include helpers }.new
    candidates = candidates.group_by { _1.fetch("helper") }
    unresolved = {}
    paths = routes.named_routes.sort_by { |name, _| name }.filter_map do |name, route|
      method = "#{name}_path"
      # A segment constraint rejects the probe values, and the model has no
      # constraints, so such a helper stays untyped with its reason.
      if (route.requirements.keys - %i[controller action]).any?
        unresolved[method] = "path segment constraint"
        next
      end
      row = observe_helper(helpers, method, route.required_parts, route.segment_keys.include?(:format))
      keys = candidates.fetch(method, []).map { _1.fetch("key") }.uniq
      result = row.merge(query_options(helpers, row, keys))
      result.merge(included: included_helper?(included, result, keys))
    end
    # A direct route is a block the app writes, outside the model.
    routes.named_routes.helper_names.each do |helper|
      name = helper.to_s
      next unless name.end_with?("_path") && !routes.named_routes.key?(name.delete_suffix("_path"))
      unresolved[name] = "direct route"
    end
    rows ? { paths: } : { paths:, unresolved_helpers: unresolved.sort.to_h }
  end

  def self.included_helper?(included, expected, keys)
    named = expected.fetch(:name)
    observed = observe_helper(included, named, expected.fetch(:required), expected.fetch(:format_segment))
    observed.merge(query_options(included, observed, keys)) == expected
  rescue RuntimeError, ArgumentError, NoMethodError, ActionController::UrlGenerationError
    false
  end

  # A test of the application's own kind, run here with no fixtures and no
  # transaction.
  def self.run_test(name, parent, controller: nil, driver: nil, &body)
    test = Class.new(parent) do
      # Rack::Test needs no browser; the default driver loads Selenium.
      driven_by driver if driver
      self.use_transactional_tests = false if respond_to?(:use_transactional_tests=)
      self.fixture_paths = [] if respond_to?(:fixture_paths=)
      define_method(:test_route, &body)
    end
    const_set(name, test)
    test.tests(controller) if controller
    result = test.new("test_route").run
    raise "#{name}: #{result.failures.map(&:message).join('; ')}" unless result.passed?
  end
end

Contracts::Conformance.run("routes", plan: :required) do |check|
  require "action_controller"
  asked = check.asked.fetch("config/routes.rb")
  # The contract writes nothing for a routes file that it does not read.
  next check.saw(unresolved: asked ? asked.fetch("unresolved") : "missing routes") if asked.nil? || asked["unresolved"]

  # The query keys of a made-up route set: a key that only names a query,
  # a required path key, and a reserved Rails option.
  made = ActionDispatch::Routing::RouteSet.new
  made.draw do
    get "search" => "parcels#search", as: :search
    resources :parcels, only: :show
  end
  search = RoutesConformance.observe_helper(made.url_helpers, "search_path", [], true)
  parcel = RoutesConformance.observe_helper(made.url_helpers, "parcel_path", [:id], true)
  check.holds("a key that names no path segment is a query key, and a reserved option is not") do
    RoutesConformance.query_options(made.url_helpers, search, %w[id host q]) ==
      { query_keys: %w[id q], unresolved_query_keys: { "host" => "reserved Rails option" } }
  end
  check.holds("a required path key is no query key") do
    RoutesConformance.query_options(made.url_helpers, parcel, %w[id q]) ==
      { query_keys: ["q"], unresolved_query_keys: { "id" => "required path key" } }
  end

  seen = RoutesConformance.observe(asked, check.asked.fetch("{app/controllers,test}/**/*.rb"))
  check.saw(**seen)
  next if seen[:unresolved]

  # A named route helper of the application's own routes, where an
  # application calls one.
  require "action_dispatch/testing/test_request"
  # rails/test_help installs Minitest's run at exit, which would run these
  # tests again after the output is written. The check runs them itself.
  require "minitest"
  Minitest.class_variable_set(:@@installed_at_exit, true)
  ActiveRecord.maintain_test_schema = false if defined?(ActiveRecord.maintain_test_schema)
  require "rails/test_help"

  route = Rails.application.routes.routes.select(&:name).min_by { [_1.required_parts.size, _1.name] }
  check.holds("the application has a named route") { route }
  name = "#{route.name}_path"
  args = route.required_parts.each_index.map { "marker-#{_1}" }
  expected = Rails.application.routes.url_helpers.public_send(name, *args)
  check.holds("a route helper answers a path") { expected.is_a?(String) && expected.start_with?("/") }

  # A subclass of ActionController::Base takes the app's routes when it is
  # made; the base class itself holds none.
  probe = Class.new(ActionController::Base)
  RoutesConformance.const_set(:ProbeController, probe)
  controller = probe.new
  controller.set_request!(ActionDispatch::TestRequest.create)
  check.holds("a view answers the path") { controller.view_context.public_send(name, *args) == expected }

  answered = nil
  RoutesConformance.run_test(:ControllerTest, ActionController::TestCase, controller: probe) do
    raise "No routes set before setup" unless @routes.equal?(Rails.application.routes)
    answered = public_send(name, *args)
    assert_kind_of String, answered
  end
  check.holds("a controller test answers the path") { answered == expected }

  begin
    require "action_dispatch/system_test_case"
    system = nil
    RoutesConformance.run_test(:SystemTest, ActionDispatch::SystemTestCase, driver: :rack_test) do
      system = public_send(name, *args)
      assert_kind_of String, system
    end
    check.holds("a system test answers the path") { URI(system).path == expected }
  rescue LoadError
    # An application with no system test case has none to answer.
  end

  record = Class.new do
    include ActiveRecord::Integration
    attr_accessor :id
    # Active Record::Core holds the delimiter; the class reads the app's own.
    def self.param_delimiter = ActiveRecord::Base.param_delimiter
  end
  param = record.new
  given = [nil, 12, "ab", [1, 2]].map do |id|
    param.id = id
    param.to_param
  end
  check.holds("Active Record's to_param gives nil without an id, else a String") do
    given == [nil, "12", "ab", ["1", "2"].join(ActiveRecord::Base.param_delimiter)]
  end
end

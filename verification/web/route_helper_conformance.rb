# frozen_string_literal: true

# Observes where a named route helper answers outside the routes module: in
# a view, in a controller test, and in a system test, and Active Record's own
# to_param, which a helper calls on a record. It boots the app as
# route_plan_conformance.rb does and reads no database: the tests run with
# no fixtures and no transaction, and to_param runs on a class that holds
# Active Record's Integration module alone.

require "json"
require "uri"
if ENV["SIGFACTORY_ROUTE_APP"]
  ENV["RAILS_ENV"] = "test"
  require File.join(ENV.fetch("SIGFACTORY_ROUTE_APP"), "config/environment")
else
  ENV["RAILS_ENV"] = "test"
  ENV["DATABASE_URL"] = "sqlite3::memory:"
  require_relative "../../test/fixture/shop/config/environment"
end
require "action_controller"
require "action_dispatch/testing/test_request"
# rails/test_help installs Minitest's run at exit, which would run these
# tests again after the output is written. The check runs them itself.
require "minitest"
Minitest.class_variable_set(:@@installed_at_exit, true)
ActiveRecord.maintain_test_schema = false if defined?(ActiveRecord.maintain_test_schema)
require "rails/test_help"

module RouteHelperConformance
  def self.helper
    route = Rails.application.routes.routes.select(&:name).min_by { [_1.required_parts.size, _1.name] }
    raise "No named route" unless route
    ["#{route.name}_path", route.required_parts.each_index.map { "marker-#{_1}" }]
  end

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

name, args = RouteHelperConformance.helper
expected = Rails.application.routes.url_helpers.public_send(name, *args)
raise "Route helper did not answer a path" unless expected.is_a?(String) && expected.start_with?("/")
seen = {}

# A subclass of ActionController::Base takes the app's routes when it is
# made; the base class itself holds none.
probe = Class.new(ActionController::Base)
RouteHelperConformance.const_set(:ProbeController, probe)
controller = probe.new
controller.set_request!(ActionDispatch::TestRequest.create)
seen["view"] = controller.view_context.public_send(name, *args)
RouteHelperConformance.run_test(:ControllerTest, ActionController::TestCase, controller: probe) do
  raise "No routes set before setup" unless @routes.equal?(Rails.application.routes)
  seen["controller_test"] = public_send(name, *args)
  assert_kind_of String, seen["controller_test"]
end

begin
  require "action_dispatch/system_test_case"
  RouteHelperConformance.run_test(:SystemTest, ActionDispatch::SystemTestCase, driver: :rack_test) do
    seen["system_test"] = public_send(name, *args)
    assert_kind_of String, seen["system_test"]
  end
rescue LoadError => error
  seen["system_test"] = "unloaded: #{error.message}"
end

record = Class.new do
  include ActiveRecord::Integration
  attr_accessor :id
  # Active Record::Core holds the delimiter; the class reads the app's own.
  def self.param_delimiter = ActiveRecord::Base.param_delimiter
end
param = record.new
seen["to_param"] = [nil, 12, "ab", [1, 2]].map do |id|
  param.id = id
  param.to_param
end

joined = [nil, "12", "ab", ["1", "2"].join(ActiveRecord::Base.param_delimiter)]
unless seen.values_at("view", "controller_test").all?(expected) && seen["to_param"] == joined
  raise "Unexpected route helper results #{seen}"
end
system = seen["system_test"]
raise "Unexpected system test path #{system}" unless system.start_with?("unloaded: ") || URI(system).path == expected
puts JSON.pretty_generate(helper: name, path: expected, observed: seen)

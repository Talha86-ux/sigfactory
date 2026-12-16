# frozen_string_literal: true

# Makes an integration test, and a system test where Capybara is there,
# of a route set of its own, and hands the contract the path each gives
# for a named route it does not define.
#
# It runs on the archives: the form installs the locked actionpack, and
# its locked dependencies, for a child Ruby, and holds the files to the
# plan's digests. A lock with no Capybara holds no system test, and the
# system test is then not observed here.

require_relative "../../../conformance"
require_relative "routed_tests"

Contracts::Conformance.run("routed_tests", on: :archives, dependencies_of: %w[actionpack]) do |check|
  require "active_support/all"
  require "action_dispatch"
  require "action_controller"
  require "action_dispatch/testing/integration"

  routes = ActionDispatch::Routing::RouteSet.new
  routes.draw { get "/shelves/:id", to: "shelves#show", as: :shelf }
  app = Class.new do
    define_method(:routes) { routes }
    def call(_env) = [200, {}, []]
  end.new
  # The Action Dispatch railtie sets the test app to the Rails application.
  ActionDispatch.test_app = app

  integration = Class.new(ActionDispatch::IntegrationTest).new("test_it")
  check.holds("an integration test defines no route helper of its own") do
    !ActionDispatch::IntegrationTest.method_defined?(:shelf_path)
  end
  # A class with no test of its own that includes the runner, as a request
  # spec group does: its app is the one the test app names.
  runner = Class.new do
    include ActionDispatch::Integration::Runner
    def app = ActionDispatch.test_app
  end.new
  check.holds("a class that includes the runner defines no route helper of its own") do
    !runner.class.method_defined?(:shelf_path)
  end
  paths = check.observing do
    { Contracts::RoutedTests::INTEGRATION => integration.shelf_path(3), Contracts::RoutedTests::RUNNER => runner.shelf_path(3) }
  end

  begin
    require "action_dispatch/system_test_case"
  rescue LoadError
    # A lock with no Capybara holds no system test.
  else
    # Rack::Test needs no browser, which the default driver starts.
    system = Class.new(ActionDispatch::SystemTestCase) { driven_by :rack_test }.new("test_it")
    check.holds("a system test answers the path of a named route") { system.shelf_path(3) == "/shelves/3" }
  end
  check.saw(paths:)
end

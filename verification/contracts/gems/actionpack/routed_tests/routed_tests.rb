# frozen_string_literal: true

# The contract of the route helpers a test of Action Dispatch answers: an
# integration test or a system test hands a name it does not define to an
# object that includes the app's route helpers. README.md beside this
# file says what it stands on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem gives the route helpers to the tests of these
# classes. routed_tests_conformance.rb loads Action Dispatch, in a child
# Ruby.

require_relative "../../../contract"

module Contracts
  class RoutedTests < Contract
    about "The route helpers of a test of Action Dispatch: an integration test, and any class that includes its integration runner, " \
      "answers them through its integration session, " \
      "and a system test through its url_helpers object, each of which includes the route helpers of the test app."

    INTEGRATION = "ActionDispatch::IntegrationTest"
    SYSTEM = "ActionDispatch::SystemTestCase"
    RUNNER = "ActionDispatch::Integration::Runner"

    stands_on "actionpack",
      "lib/action_dispatch/testing/integration.rb" => [
        "ActionDispatch::Integration::Runner#integration_session: @integration_session ||= create_session(app)",
        "ActionDispatch::Integration::Runner#create_session: include app.routes.url_helpers",
        "ActionDispatch::Integration::Runner#method_missing: integration_session.public_send(method, ...).tap do"
      ],
      "lib/action_dispatch/system_test_case.rb" => [
        "ActionDispatch::SystemTestCase#url_helpers: include ActionDispatch.test_app.routes.url_helpers",
        "ActionDispatch::SystemTestCase#method_missing: url_helpers.public_send(name, ...)"
      ]
    at_run_time "the app of the test", assumed: "the app is the Rails application, whose routes are a RouteSet, as the Action Dispatch railtie sets ActionDispatch.test_app"
    at_run_time "the routes the app draws", free: "the gem gives the route helpers that the app's routes give, which it reads from the booted app"
    # It makes an integration test of a route set of its own, in a child
    # Ruby on the locked archives, and a system test where Capybara is
    # there.
    observed_by "routed_tests_conformance", on: :archives
    assumes "the test app is the Rails application, as the Action Dispatch railtie sets it",
      "no file of the application defines the methods below again, or method_missing in a test",
      "a class that includes the runner defines no method_missing that comes before the runner's"

    INTEGRATION_BY = ["ActionDispatch::Integration::Runner#integration_session", "ActionDispatch::Integration::Runner#create_session",
                      "ActionDispatch::Integration::Runner#method_missing"].freeze
    SYSTEM_BY = ["ActionDispatch::SystemTestCase#url_helpers", "ActionDispatch::SystemTestCase#method_missing"].freeze
    routed_tests INTEGRATION, by: INTEGRATION_BY
    # A class that mixes the runner in, such as rspec-rails's request
    # group, has the same method_missing and the same session.
    routed_tests RUNNER, by: INTEGRATION_BY
    routed_tests SYSTEM, by: SYSTEM_BY

    # What the conformance must see: the path an integration test of a
    # route set of its own, and a plain class that includes the runner,
    # give for a named route.
    PATHS = { INTEGRATION => "/shelves/3", RUNNER => "/shelves/3" }.freeze
    SEEN = { "paths" => PATHS }.freeze

    def self.write(page)
      page.observed(**SEEN)
    end

    # RoutedTests.lean holds the path each kind of test gave to the path
    # the model's route helper gives for the conformance's route.
    def self.certify(lean, report, _signatures)
      paths = report.fetch("observations").fetch("paths")
      lean.decide "agrees", lean.list(PATHS.keys.map { lean.string(paths.fetch(_1)) }),
        about: "Each kind of test gave the path of the named route."
    end
  end
end

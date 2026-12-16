# Routed tests

How a test of Action Dispatch answers the app's route helpers: `shelf_path(3)` in an integration test or a system test.

## What it gives

- An integration test hands a name it does not define to its integration session (`method_missing`), which `integration_session` makes once with `create_session(app)`. The session's class includes the url helpers and the mounted helpers of the app's routes.
- A system test hands such a name to its `url_helpers` object (`method_missing`), which includes the url helpers and the mounted helpers of the routes of `ActionDispatch.test_app`.
- A class that includes the integration runner, as rspec-rails's request group does, has the same `method_missing` and session.
- The gem then gives the route helpers to each direct subclass of `ActionDispatch::IntegrationTest` and `ActionDispatch::SystemTestCase` that the checked code defines, and to each class of the checked code whose mixins, as the facts give them, include `ActionDispatch::Integration::Runner`.

## What the gem ships

The contract writes no signature. It ships as three contracts, with `routed_tests "ActionDispatch::IntegrationTest"`, `routed_tests "ActionDispatch::Integration::Runner"`, and `routed_tests "ActionDispatch::SystemTestCase"`, each standing on the methods of its own `by:`. The gem gives the route helpers to the tests of a class only where the app holds the reviewed bodies of all of them. Elsewhere it gives none, and `sigfactory untyped` gives the reason, which names the method that the app holds another body of, or that the app cannot load the class, as an app with no Capybara cannot load the system test case.

## What it stands on

- The marker lines of `stands_on` in the locked actionpack: `integration_session`, `create_session`, and `method_missing` of the integration runner, and `url_helpers` and `method_missing` of the system test case.
- `routed_tests_conformance.rb` runs on the locked archives of Action Pack. It draws a route set of its own, sets the test app to an app with those routes as the Action Dispatch railtie does, and sees the path an integration test, and a plain class that includes the runner, give for a named route they do not define. Where the lock holds Capybara it sees the same of a system test; the shop's lock holds none, so there it does not.

## What it assumes

- The test app is the Rails application, whose routes are a route set, as the Action Dispatch railtie sets it.
- No file of the app defines the methods above again, or `method_missing` in a test.
- A class that includes the runner defines no `method_missing` that comes before the runner's.

The contract has no Lean model: it gives no type, only which tests answer the route helpers, and the conformance sees them answer.

# Tests

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Test assertions for matches and collections

This contract has a folder of its own: [contracts/gems/minitest/assertion_calls](../contracts/gems/minitest/assertion_calls/README.md).

## Action Cable broadcasts

These contracts have folders of their own: [contracts/gems/actioncable/cable_assertions](../contracts/gems/actioncable/cable_assertions/README.md), and [contracts/gems/turbo-rails/turbo_test_helper](../contracts/gems/turbo-rails/turbo_test_helper/README.md) for the assertions that Turbo gives every test case.

## Integration test contracts

This contract has a folder of its own: [contracts/gems/actionpack/integration](../contracts/gems/actionpack/integration/README.md).

## Test classes the checker declares

`ActionDispatch::SystemTestCase` is one of the checked bases, and a test that inherits an app test case, such as `ApplicationSystemTestCase`, is declared when that case reaches a checked base. A system test answers the app's route helpers, as its `method_missing` forwards a name its `url_helpers` answer; the archive markers say so.

`ActionCable::Connection::TestCase` is a checked base too, and a test class may be written inside an app module, such as `module ApplicationCable` around `class ConnectionTest`. Where the app locks Action Cable, the Rails surface conformance loads it and lists the Action Cable classes the app names; a skeleton class may inherit `ActionCable::Connection::Base` or `ActionCable::Channel::Base` and call their macros, such as `identified_by`.

A test class may be named three or more names deep, such as `Oauth::Client::MetadataDocumentTest`, when its first name is an app module and each middle name is an Active Record model of the app or a directory the autoloader makes a module, such as `Accounts::OutsideApps`. The test signature reopens such a model without its superclass, so the file stands alone in a probe.

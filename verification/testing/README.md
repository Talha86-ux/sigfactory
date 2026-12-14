# Tests

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## The test environment

[Test conformance](test_trace.rb) runs both original OrderTest cases through
Rails and Minitest autorun on an in-memory copy of the schema. The test
process loads the schema before rails/test_help and disables automatic
schema maintenance for this process. The after-run hook requires both
setups, two successful test bodies and three total assertions. The
registered blocks execute on OrderTest instances. The test helper returns
a Customer. Time.current is exercised with and without a default zone.

[Contracts](test_contracts.rb) check the active methods against the gem
archives. Nine appear directly in the static inventory. Active Support
defines test under an unless defined?(Spec) guard. The additional
declaration requires a matching owner, parameter list, live source line,
reviewed digest and conditional syntax. These are separate test-specific
contracts. The original gem coverage count stays unchanged.
The shop setup uses single-record create! and an order association whose
interface combines its original listing extension with the exercised
creation call. The last measurement uses test_scopes.rbs in place of
key_scopes.rbs and adds testing.rbs.

[Caller checks](test_callers.rb) reject nine mutations while retaining
the original tests and helper. Equality arguments are independent. In
this Minitest version 1 equals 1.0 but expecting nil fails even for nil.
An empty array passes assert_empty and accounts for two assertions.
The public empty? interface is conservative. Minitest also accepts a
private empty? through __send__, as the conformance demonstrates. The tested
domain includes block-based registrations and optional string messages.
It does not cover method-name setup hooks, deferred messages or all
ways a Ruby test can be registered.

[Assertions](../lean/Assertions.lean) models normal returns and assertion failures
for observed predicate inputs. [The certificate bridge](test_certificates.rb)
checks the generated true result types and the outcomes and assertion
counts of seven live probes. The proof assumes Ruby's reported equality,
nil and emptiness inputs. It makes no claim that well-typed assertions
will pass, or that arbitrary user predicates terminate.

## Test assertions for matches and collections

The portable checker conformances the locked Minitest archive in an isolated
process with the corresponding Rails test case. It verifies the Rails
alias for `assert_no_match` and tests matching and nonmatching strings,
empty and nonempty collections, and membership. The match assertion
returns `MatchData` on success for a string or regular expression
pattern. String patterns are escaped before matching.

The membership declaration requires an `include?` method that accepts
the element type. The empty assertion accepts any test subject and
reports a failed assertion for a subject without `empty?`. The conformance
checks failure as well as normal results. Lean checks that the emitted
result type agrees with the conformance, and Steep rejects an incorrect
result type and a non-pattern argument.

### Action Cable broadcasts

The portable checker conformances Action Cable's test helper on a private test
adapter with the locked Minitest version. It verifies the count of
messages already on a stream and the count sent during a block,
including a block that sends to a different stream. The block form
restores the earlier messages and then appends the newly captured
messages. Payload matching uses Action Cable's JSON normalization.

The signatures are available to `ActionCable::TestCase`. For a pinned
Turbo Rails test hook, the checker also records its inclusion of the
helper in `ActiveSupport::TestCase`. The conformance exercises the archived
Turbo helper inclusion on a synthetic test class. Application suites
are checked under normal Rails test loading with Active Job present.
Lean distinguishes total count from block count, and Steep checks
the stream, count, optional block, and successful result.
The conformance installs minitest and the locked Action Cable closure from
the archive cache when the running Ruby lacks them. A locked version
that still cannot load leaves the plan unresolved.

## Integration test contracts

The integrated stage uses the locked Action Pack, Rack, Rack Test and
Rails DOM Testing sources to recover request and assertion methods for
standard `ActionDispatch::IntegrationTest` subclasses. The signatures
cover GET and POST with ordinary request parameters, numeric and symbolic
response assertions, and CSS selectors with common comparison arguments,
positional or as keywords (`text:`, `count:`). `get` and `post` take the
keywords the locked `Session#process` takes, read from its parameters:
`query:` and `body:` come with Rails 8.2, and a keyword this contract has
no type for stays untyped.
A conformance lists the public methods of the locked Nokogiri and its node set;
the declarations type the ones the contract needs and leave the rest
untyped.
When the app's routes are available, the same named path signatures are
included on the integration test class.

The selector result is nullable. A regular empty selection returns an
empty Nokogiri node set. The special assertion that the document has no
body returns nil when asked for a count of zero.
[Integration.lean](../lean/Integration.lean) models those return paths and
checks the alternatives from the emitted RBS.

To reproduce the runtime observations in a fresh process, use the
lockfile, the archive cache for the current platform and the inventory
from a portable run.

```sh
bash verification/testing/integration_check.sh "$app/Gemfile.lock" "$cache" \
  "$output/gems.json" "$output/integration-observations.json"
```

The conformance activates the locked dependency closure and exercises a
small in-memory Rack app with route helpers. It verifies status returns,
response assertions, the selector result and block argument, and
rejected calls. The modeled request values exclude arbitrary Rack
environments and multipart uploads. Selector substitutions and the
full Nokogiri node-set API remain unresolved.

## Controller test requests

[Controller tests](portable_controller_tests.rb) declare `get`, `post`,
`patch`, `put`, `delete` and `head` on `ActionController::TestCase` where
an app has direct subclasses of it. The locked source shows each helper
calling `process` with its own HTTP method and the rest of its keywords,
so a helper takes the keywords of `process` but `method`.
[ControllerTest](../lean/ControllerTest.lean) proves that rule, and
[the certificates](controller_test_certificates.rb) check each declared
helper against it. The keyword values are hypotheses from the arguments
tests write, as in the integration contract. The result stays untyped,
because the test response class is not declared yet.

## Capybara on integration tests

Capybara's DSL is mixed in by the application's test helper, not by Rails.
The contract applies only when `test/test_helper.rb` includes
`Capybara::DSL` directly in the body of `ActionDispatch::IntegrationTest`.
An include inside a method or a condition adds nothing: the file does not
settle whether the methods are there.

The locked Capybara archive supplies the method list and the bodies. A
conformance drives `rack_test` against a one-page Rack app and records what
`visit`, `page`, `click_button`, `fill_in`, and the other calls return.
`page` is a `Capybara::Session`. A click, `fill_in`, and `select` return
the element they used. `check` and `uncheck` return that element or nil,
because the label path can find the box already set. `has_content?` is
a boolean. `all` is a `Capybara::Result`. `text` is a String. `visit`
stays untyped, because the method returns whatever the driver returns,
and `within` stays untyped, because it returns whatever its block returns.
Every other public method of the session, the element, the result, and
the DSL is declared untyped.

[Capybara.lean](../lean/Capybara.lean) says a class that did not include
the DSL answers none of these names, and that `visitt` is not one of them.
The probe accepts the calls the conformance ran and rejects `visitt`, a
`fill_in` without `with:`, and a `visit` with two arguments.

`ActionDispatch::SystemTestCase` is one of the checked bases, and a test that inherits an app test case, such as `ApplicationSystemTestCase`, is declared when that case reaches a checked base. A system test answers the app's route helpers, as its `method_missing` forwards a name its `url_helpers` answer; the archive markers say so.

`ActionCable::Connection::TestCase` is a checked base too, and a test class may be written inside an app module, such as `module ApplicationCable` around `class ConnectionTest`. Where the app locks Action Cable, the Rails surface conformance loads it and lists the Action Cable classes the app names; a skeleton class may inherit `ActionCable::Connection::Base` or `ActionCable::Channel::Base` and call their macros, such as `identified_by`.

A test class may be named three or more names deep, such as `Oauth::Client::MetadataDocumentTest`, when its first name is an app module and each middle name is an Active Record model of the app or a directory the autoloader makes a module, such as `Accounts::OutsideApps`. The test signature reopens such a model without its superclass, so the file stands alone in a probe.

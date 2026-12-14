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

This contract has a folder of its own: [contracts/gems/minitest/assertion_calls](../contracts/gems/minitest/assertion_calls/README.md).

## Action Cable broadcasts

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

This contract has a folder of its own: [contracts/gems/actionpack/integration](../contracts/gems/actionpack/integration/README.md).

## Test classes the checker declares

`ActionDispatch::SystemTestCase` is one of the checked bases, and a test that inherits an app test case, such as `ApplicationSystemTestCase`, is declared when that case reaches a checked base. A system test answers the app's route helpers, as its `method_missing` forwards a name its `url_helpers` answer; the archive markers say so.

`ActionCable::Connection::TestCase` is a checked base too, and a test class may be written inside an app module, such as `module ApplicationCable` around `class ConnectionTest`. Where the app locks Action Cable, the Rails surface conformance loads it and lists the Action Cable classes the app names; a skeleton class may inherit `ActionCable::Connection::Base` or `ActionCable::Channel::Base` and call their macros, such as `identified_by`.

A test class may be named three or more names deep, such as `Oauth::Client::MetadataDocumentTest`, when its first name is an app module and each middle name is an Active Record model of the app or a directory the autoloader makes a module, such as `Accounts::OutsideApps`. The test signature reopens such a model without its superclass, so the file stands alone in a probe.

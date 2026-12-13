# Controllers and requests

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Parameters in controllers

The parameterized stage recognizes conventional controller ancestors
and checks the locked Action Pack source for the params reader,
strong parameter methods and permitted scalar table. It checks the
Active Support source for presence. The emitted signatures model
raw parameter reads separately from a single-symbol expect call.
Raw request values may include an array or parameter mapping. Expect
filters to a scalar and raises for a missing or blank value, while
retaining false.

The runtime replay checks the scalar table against Rails and
confirms the wrapping of hashes and nested array values.
[Parameters.lean](../lean/Parameters.lean) proves that a successful modeled
expect call returns a scalar other than nil. The certificate reads
back the scalar alternatives and the expect signature. The rule
assumes standard HTTP values and ordinary Rails dispatch, including
the standard strong parameter implementation.

## Named route helpers

The routed stage reads a literal subset of the routing DSL as data
and replays it in a fresh route set. It supports a root route, named
static GET routes, and resources with simple singularization, explicit
actions, member POST routes and nested singleton resources. The replay
checks the locked Action Pack routing sources against the installed
version. It observes required path keys and the optional format
segment and exercises positional and named path arguments, `format`,
`anchor`, missing arguments and a parameter with a nil `to_param`.

[Routes.lean](../lean/Routes.lean) models the route names, required path keys
and allowed call shapes. The certificate compares the model with the
Rails observations and checks the overloads parsed from the emitted
RBS. Ordinary positional format arguments are modeled when the path
has a format segment. For a root route, Rails ignores an extra
positional format argument and treats keyword `format` as a query
parameter. The contract accepts the keyword form. Query keys are added only when
they appear as string literals in recognized call sites and the replay
can round-trip the key and its escaped values without changing the path.
A required path key or a reserved Rails option cannot become a query
key through this rule. Mixed positional and named path parameters,
non-string query values and app-specific route changes remain outside
the model. The controller types assume
standard helper inclusion and dispatch.

Run `bundle exec ruby ../../../verification/web/route_query_cases.rb` from
`test/fixture/shop` to replay the query, required path key and reserved
option cases.

## Request cookies and cookie jars

The cookie stage checks the locked Action Pack and Rack sources, then
replays cookie access with the verifier's fixture. It keeps the parsed
request header separate from the mutable cookie jar. Rack's header
parser can produce nil for an entry without an equals sign. The parsed
header therefore has string keys and nullable string values under the
standard Rack cookie cache assumption.

A mutable jar can store an integer and return it directly within the
same request. A later request sees the corresponding string from the
header. Signed and encrypted jars can return decoded non-string
values, and invalid values can return nil. The generated types identify
each jar in the chain. Reads from those jars use `top` until a
serializer and the relevant writes are established. In Steep, a
caller must refine those values before using them as strings.

[Cookie.lean](../lean/Cookie.lean) models parsed header values and values after
a write. The certificate checks the generated declarations and the
observed types. The replay exercises a signed false, a signed integer,
an encrypted array and invalid cookies using the fixture configuration.

## String issuers for signed cookies

The writer audit recognizes a literal signed-cookie key that a controller
reads and fills on a blank value with `SecureRandom.hex`. It records the
reader and writer locations and counts the direct writes in the
application sources. Dynamic cookie keys, a jar that leaves this
recognized access pattern and an additional writer prevent a
single-writer result.

The formatter signature comes from the locked `securerandom` gem and the
running Ruby's `Random::Formatter` source. The replay checks the active
method and observes representative hexadecimal lengths.
[CookieWriter.lean](../lean/CookieWriter.lean) proves that the hexadecimal model
produces two digits per byte and that the modeled issuer returns a
string when the cached value is absent or a string. The same replay
preserves a previously signed integer that the blank-value guard
accepts. The per-key string result stays conditional on the report's
history and dispatch assumptions, while the ordinary RBS captures the
formatter's string result.

## Redirect returns and assertions

The redirect stage models ordinary string targets and integer or symbol
status options. A normal `redirect_to` returns the status assigned to the
response. An already-performed response raises on a second redirect.
`assert_redirected_to` returns true after checking the status and
destination. Its default status check uses the 300 through 399 range.
An explicit status can also match a response outside that range.

[Redirect.lean](../lean/Redirect.lean) models status assignment and the default
and explicit assertion checks. The replay exercises the redirect
controller and integration assertions with a local in-memory endpoint.
It also runs with a notification subscriber to check the instrumented
return path. The report records which Minitest source ran and whether it
matches the locked assertion source. To replay with the full locked
closure, prepare an activation file as in the archive replay section
using the `actionpack`, `rack-test` and `minitest` roots, then run
`ruby verification/web/redirect_replay.rb "$output/redirect_plan.json" "$state/activation.tsv"`.

## Controller response blocks

The controller response stage checks the locked Action Pack sources for
`head` and `respond_to`. The replay builds an empty response with
`head :no_content` and observes a Ruby return of true and an HTTP
status of 204. For a recognized Turbo MIME registration it also replays
a two-format wrapper. The HTML block returns a redirect status and the
Turbo Stream block returns true.

The rule accepts distinct, explicitly registered formats with zero-argument
response blocks whose return values are known. The generated RBS preserves
the wrapper's visibility. The checker's copy of the source uses a
return-type assertion for the `respond_to` expression. The original
application is read only. Variant blocks, implicit responses, unrecognized
formats and arbitrary block bodies stay unresolved.

[ControllerResponse.lean](../lean/ControllerResponse.lean) proves that a selected
return kind comes from a registered arm. Its generated certificate checks
that the wrapper's union includes every modeled arm. Runtime replay also
covers an unsupported format, a registration without a block and the
first block winning when a format is registered twice.

## Status codes from Rack symbols

`Rack::Utils.status_code` in rack 3.2.9 is observed in the shop smoke run but left uninferred.
Its body looks up a Symbol in `SYMBOL_TO_STATUS_CODE`, then in the private obsolete table, which warns, and raises `ArgumentError` for any other Symbol.
Every other argument answers `to_i`.
So `(Symbol) -> Integer` is wrong: `status_code(:nope)` raises.

The contract is `def self.status_code: (::_ToI | :continue | ... ) -> ::Integer`, with one literal for each of the 60 names of the live table.
The four obsolete names are left out on purpose: they return an Integer but warn that a future Rack removes them.

```sh
bash verification/web/status_code_check.sh /tmp/shopcache "$run/status_code"
```

- `status_code_observation.rb` runs in the shop bundle. It compares `lib/rack/utils.rb` with the file in the checksum-verified archive, pins the method's 15 lines by digest, and records the tables and the outcome of each table name, each obsolete name, two unknown names, six convertible values, and an object without `to_i`.
- `status_code_contract.rb write` checks the archive digest against the shop lockfile and writes the RBS and its evidence. `certify` refuses a stale observation or RBS, parses the RBS again, and writes `StatusCodeCertificate.lean`.
- `lean/StatusCode.lean` models the body. `sound` proves that every argument the signature admits returns an Integer without a warning when each literal is a table key. `complete` proves that the signature admits every table name. `symbol_too_wide` and `obsolete_warns` prove the other two outcomes.
- The certificate proves by `decide` that the literals parsed from the RBS equal the table keys, that the model predicts all 72 observed outcomes, and that `:nope` and `:not_a_status` raise.
- `status_code_callers.rb` runs Steep on `status_code_probe/` twice. With `(untyped) -> untyped`, Steep refuses nothing and cannot check the 7 calls on the result. With the contract, it accepts the 6 positive calls and refuses the 5 negative ones: an unknown name, an obsolete name, a `Symbol` from `to_sym`, an object without `to_i`, and `upcase` on the Integer result. `diagnostics.json` keeps both lists.

A widened RBS (`:nope` added, digest updated) fails `literals_are_keys`, and an observation whose code differs from the table (digest updated) fails `replayed`.

The proof rests on these premises, which the run checks only as far as stated:

- `to_i` returns an Integer, as `_ToI` says. Ruby does not check it.
- `is_a?(Symbol)` is not redefined, and no code defines `Symbol#to_i`.
- The table does not change after load. It is not frozen; the observation reads it once.
- The method's lines match the pinned digest. A rack upgrade needs a new review of the model.

The instance method that `module_function` also defines is not declared. Rails callers such as `head :not_found` reach the method through Action Dispatch, which this run does not replay.

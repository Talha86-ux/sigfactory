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

The runtime conformance checks the scalar table against Rails and
confirms the wrapping of hashes and nested array values.
[Parameters.lean](../lean/Parameters.lean) proves that a successful modeled
expect call returns a scalar other than nil. The certificate reads
back the scalar alternatives and the expect signature. The rule
assumes standard HTTP values and ordinary Rails dispatch, including
the standard strong parameter implementation.

## Named route helpers

The routed stage reads a literal subset of the routing DSL as data
and conformances it in a fresh route set. It supports a root route, named
static GET routes, and resources with simple singularization, explicit
actions, member POST routes and nested singleton resources. The conformance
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
they appear as string literals in recognized call sites and the conformance
can round-trip the key and its escaped values without changing the path.
A required path key or a reserved Rails option cannot become a query
key through this rule. Mixed positional and named path parameters,
non-string query values and app-specific route changes remain outside
the model. The controller types assume
standard helper inclusion and dispatch.

When `config/routes.rb` uses a declaration outside that subset, as
Writebook does, the conformance draws the app's own block, as written, in
a fresh route set inside the shop, with the app's gems. There is then no
rule set to compare the observation with, so only the signatures are
checked against the model, helper by helper. A helper whose route has a
path segment constraint, or that `direct` defines, stays untyped. A
keyword overload lists its required keys in the route's key order, which
the model keeps.

A block that needs the app's own models cannot be drawn inside the shop:
CodeTriage's `devise_for :users` reads the `User` model's Devise modules,
and the shop cannot boot on CodeTriage's gems. With only
`SIGFACTORY_TARGET_GEMFILE`, the conformance boots the prepared copy of the
target in its test environment instead, checks that its
`config/routes.rb` has the planned digest and that the booted application
is the class the draw names (`CodeTriage::Application.routes.draw`), loads
the files the routes file requires first (`sidekiq/web`), and draws the
block in a fresh route set. Each URL form and each helper the conformance
could not type is declared untyped on the controllers and on the
integration and controller tests, so a misspelled helper is still
refused.

Lobsters names a model constant in a constraint (`Category::CATEGORY_FORMAT`). Drawn inside the shop, such a block raises `NameError`, and the conformance leaves the routes unresolved with the name it missed; the booted copy draws it.

A controller test reaches a named route through its controller:
`RoutingAssertions#method_missing` forwards a name the test's routes
define to `@controller`, and `rails/test_help` sets those routes to the
app's own. When the locked sources hold both and the app's test helper
requires `rails/test_help`, `ActionController::TestCase` gets the same
helper signatures as the controllers, on the assumption that the test
names the controller it tests. Its literal query keys are candidates too.

A model passed to a path helper is a path parameter when it keeps Active
Record's `to_param`, which returns nil without an id and a String
otherwise. It keeps it when the locked Active Record source matches and
no file of the app reaches it with a definition of `to_param` or `id`.
A file under `app/models` that holds one model class, after plain
`require`s, reaches only that model and its subclasses; any other such
file reaches every model. The run then assumes that no gem replaces it.

Run `bundle exec ruby ../../../verification/web/route_query_cases.rb` from
`test/fixture/shop` to check the query, required path key and reserved
option cases.

## Request cookies and cookie jars

The cookie stage checks the locked Action Pack and Rack sources, then
conformances cookie access with the verifier's fixture. It keeps the parsed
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
observed types. The conformance exercises a signed false, a signed integer,
an encrypted array and invalid cookies using the fixture configuration.

## String issuers for signed cookies

The writer audit recognizes a literal signed-cookie key that a controller
reads and fills on a blank value with `SecureRandom.hex`. It records the
reader and writer locations and counts the direct writes in the
application sources. Dynamic cookie keys, a jar that leaves this
recognized access pattern and an additional writer prevent a
single-writer result.

The formatter signature comes from the locked `securerandom` gem and the
running Ruby's `Random::Formatter` source. The conformance checks the active
method and observes representative hexadecimal lengths.
[CookieWriter.lean](../lean/CookieWriter.lean) proves that the hexadecimal model
produces two digits per byte and that the modeled issuer returns a
string when the cached value is absent or a string. The same conformance
preserves a previously signed integer that the blank-value guard
accepts. The per-key string result stays conditional on the report's
history and dispatch assumptions, while the ordinary RBS captures the
formatter's string result.

## Redirect returns and assertions

The redirect stage models ordinary string targets and integer or symbol
status options. A symbol target is a named route the route conformance typed
with no required parts: `url_for` sends that symbol to the route's url
helper with no arguments, and a route that needs a part is not a
destination. A normal `redirect_to` returns the status assigned to the
response. An already-performed response raises on a second redirect.
`assert_redirected_to` returns true after checking the status and
destination. Its default status check uses the 300 through 399 range.
An explicit status can also match a response outside that range.
The options also take the two flash types Rails adds (`notice:` and
`alert:`), `flash:` with a hash, and `allow_other_host:`. Rails moves
the flash keys to the flash before the response reads the rest, and
drops any other key without a word, so the contract refuses it. An app
that calls `add_flash_types` gets no redirect contract.

[Redirect.lean](../lean/Redirect.lean) models status assignment, the keys the flash
takes, and the default and explicit assertion checks. The conformance exercises the redirect
controller and integration assertions with a local in-memory endpoint.
It also runs with a notification subscriber to check the instrumented
return path. The report records which Minitest source ran and whether it
matches the locked assertion source. To conformance with the full locked
closure, prepare an activation file as in the archive conformance section
using the `actionpack`, `rack-test` and `minitest` roots, then run
`ruby verification/web/redirect_conformance.rb "$output/redirect_plan.json" "$state/activation.tsv"`.

## Controller response blocks

The controller response stage checks the locked Action Pack sources for
`head` and `respond_to`. The conformance builds an empty response with
`head :no_content` and observes a Ruby return of true and an HTTP
status of 204. For a recognized Turbo MIME registration it also conformances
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
that the wrapper's union includes every modeled arm. Runtime conformance also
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

A widened RBS (`:nope` added, digest updated) fails `literals_are_keys`, and an observation whose code differs from the table (digest updated) fails `conformed`.

The proof rests on these premises, which the run checks only as far as stated:

- `to_i` returns an Integer, as `_ToI` says. Ruby does not check it.
- `is_a?(Symbol)` is not redefined, and no code defines `Symbol#to_i`.
- The table does not change after load. It is not frozen; the observation reads it once.
- The method's lines match the pinned digest. A rack upgrade needs a new review of the model.

The instance method that `module_function` also defines is not declared. Rails callers such as `head :not_found` reach the method through Action Dispatch, which this run does not conformance.

## Status codes through Rails

Writebook and Campfire pass a status Symbol to `head` and to `status:`.
Rails at `439aad5` sends both through `ActionDispatch::Response.rack_status_code`, which renames `:unprocessable_entity` to `:unprocessable_content` when rack is 3.1 or later, and then calls `Rack::Utils.status_code`.
`head` also reads `nil` as `:ok` and raises for a Hash.
So Rails admits one name more than Rack, and that name does not warn through Rails.
The collection declares both methods with `untyped`.

The contract is `(::_ToI | :unprocessable_entity | <the 60 table names>) -> ::Integer` for `rack_status_code`, and the same argument with `?untyped options) -> true` for `head`.

```sh
bash verification/web/rails_status_check.sh /tmp/oss/writebook-run "$cache" "$run/rails_status"
```

The copy must be prepared as the skill says, with `bundle config set --local path` for its gems, and the cache is the one `anchor_lock.rb` filled for that target.

- `rails_status_observation.rb` runs in the booted copy. It compares both methods' files with the anchored actionpack archive, pins both bodies by digest, and records each status through `rack_status_code` and through a real `head` response.
- `rails_status_contract.rb` writes both signatures, and `certify` parses them again into `RailsStatusCertificate.lean`.
- `lean/StatusCode.lean` adds `railsRun` and `headRun` to the Rack model. `rails_sound` and `head_sound` prove that every admitted argument gives an Integer without a warning when the literals are the table keys and `:unprocessable_entity`.
- The certificate proves by `decide` that both lists of literals parsed from the RBS are `:unprocessable_entity` and the table keys, that the model predicts all 69 observed calls through each method, and that `head(:nope)` raises.
- `rails_status_callers.rb` copies the prepared application twice and checks `app` and `lib` with scarp, once with the collection as it is and once with the two declarations replaced in place. It adds `rails_status_probe.rb` to both.

On Writebook at `45422f2`, 2026-12-13:

- The 93 diagnostics of Writebook's own files do not change. The contract's long union changes the numbering of type variables and the order of union members in a few unrelated messages, so the comparison normalizes those two. A new signature file instead of the in-place replacement changed them in 6 messages.
- The contract accepts Writebook's 27 `head` calls, 3 of them with `:unprocessable_entity`, and the correct probe calls.
- It refuses the 4 wrong probe calls: a misspelled name, an obsolete name, a Symbol from `to_sym`, and a Hash.
- Typed calls go from 2369 to 2365 and untyped calls stay at 888. The 4 calls that move are the refused probe calls. `head` was already a typed call, so the contract adds checks but does not reduce untyped calls.

A widened RBS (`:nope` added, digest updated) fails `status_literals`.
The `status:` option of `render` stays unchecked: the collection takes the options of `render` as `untyped`.

## Devise and Warden helpers

`devise_for :users` defines `current_user`, `user_signed_in?`, `authenticate_user!`, and `user_session` on `ActionController::Base`. The names come from `Devise::Mapping` for that literal call. A `devise_for` inside `namespace`, or inside a condition, is not read: the model is not settled by the file alone.

The conformance checks that `current_user` is the mapping's class, and nil when nobody is signed in. The signature leaves it untyped. `::User?` refuses `present?`, `try`, and every call that sits behind `authenticate_user!`, because that filter is not a type. `user_signed_in?` is bool. `authenticate_user!` stays untyped, because a failed authentication throws. `user_session` stays untyped.

`sign_in` is declared where a test class includes `Devise::Test::ControllerHelpers` in its class body. The record is required and `scope:` is an optional keyword. `login_as` is declared where a test class includes `Warden::Test::Helpers` the same way. CodeTriage includes that module on `ActionDispatch::IntegrationTest` itself. A missing record is refused. An include written inside a method is not.

[Devise.lean](../lean/Devise.lean) says `current_<scope>` is the model or nil and `<scope>_signed_in?` is bool. The certificate reads those returns back from the RBS.

A controller written as `Oauth::BaseController` is declared where each outer name is a module, or a directory with no class file, which Zeitwerk makes a module. A controller that inherits `ActionController::API` reads `params` and the route helpers as one that inherits `ActionController::Base` does, since Rails gives both bases the same modules. Each declared controller takes the lambdas of `rate_limit`, `protect_from_forgery`, `content_security_policy`, and `allow_browser` with the controller as self, as Rails runs them.

Lobsters defines methods on the application object itself, in `class << Rails.application`. The signature adds them as untyped methods of an interface, `Rails::_ApplicationObject`, and `Rails.application` returns the application intersected with it. The certificate accepts that result. A job class whose body only writes attributes on itself, such as `self.enqueue_after_transaction_commit = true`, is settled, so it keeps its own skeleton.

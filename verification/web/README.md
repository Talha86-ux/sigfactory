# Controllers and requests

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Parameters in controllers

This contract has a folder of its own: [contracts/gems/actionpack/strong_parameters](../contracts/gems/actionpack/strong_parameters/README.md).
`portable_parameters.rb` here keeps what the other contracts of this directory share with it: the read of a locked gem's files by marker lines, and the controllers of an application with their ancestry.

## Named route helpers

This contract has a folder of its own: [contracts/gems/actionpack/routes](../contracts/gems/actionpack/routes/README.md).
`portable_routes.rb` here keeps the signature of one path helper, which the contracts and stages that give the helpers to other classes write with the same text.

## Request cookies and cookie jars

This contract has a folder of its own: [contracts/gems/actionpack/cookies](../contracts/gems/actionpack/cookies/README.md).

## String issuers for signed cookies

This contract has a folder of its own: [contracts/gems/securerandom/cookie_writers](../contracts/gems/securerandom/cookie_writers/README.md).

## Redirect returns and assertions

These contracts have folders of their own: [contracts/gems/actionpack/redirects](../contracts/gems/actionpack/redirects/README.md) and [contracts/gems/actionpack/redirect_assertions](../contracts/gems/actionpack/redirect_assertions/README.md).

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

## Namespaced controllers and the application object

A controller written as `Oauth::BaseController` is declared where each outer name is a module, or a directory with no class file, which Zeitwerk makes a module. A controller that inherits `ActionController::API` reads `params` and the route helpers as one that inherits `ActionController::Base` does, since Rails gives both bases the same modules. Each declared controller takes the lambdas of `rate_limit`, `protect_from_forgery`, `content_security_policy`, and `allow_browser` with the controller as self, as Rails runs them.

Lobsters defines methods on the application object itself, in `class << Rails.application`. The signature adds them as untyped methods of an interface, `Rails::_ApplicationObject`, and `Rails.application` returns the application intersected with it. The certificate accepts that result. A job class whose body only writes attributes on itself, such as `self.enqueue_after_transaction_commit = true`, is settled, so it keeps its own skeleton.

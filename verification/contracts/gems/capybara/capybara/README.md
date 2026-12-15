# Capybara

Capybara's DSL on integration tests: `visit`, `page`, the clicks, `fill_in`, `select`, `check`, the matchers, `all`, and `text`.

## What it writes

Only where `test/test_helper.rb` includes `Capybara::DSL` directly in the body of `ActionDispatch::IntegrationTest`. Capybara's DSL is mixed in by the application's test helper, not by Rails, and an include inside a method or a condition adds nothing: the file does not settle whether the methods are there.

- `page` is a `Capybara::Session`.
- A click, `fill_in`, and `select` return the element they used. `check` and `uncheck` return that element or nil, because the label path can find the box already set.
- `has_content?`, `has_text?`, and `has_select?` are booleans. `all` and `find_all` are a `Capybara::Result`. `text` is a String.
- `visit` stays untyped, because it returns whatever the driver returns, and `within` stays untyped, because it returns whatever its block returns.
- Every other public method of the session, the element, the result, and the DSL, as the conformance listed them, is declared untyped, so the closed classes refuse none of them.
- `ActionDispatch::IntegrationTest` includes `Capybara::DSL`.

## What it stands on

- The marker lines of `stands_on` in the locked Capybara: the bodies of each method above.
- What the blocks of `stands_on` read from the class bodies, where no marker can name a method: the DSL's loop that forwards each of `Session::DSL_METHODS` to `page`, the session's `DSL_METHODS` as `NODE_METHODS + SESSION_METHODS + MODAL_METHODS` and its loop that forwards each node method to the current scope, and the aliases `within_element`, `click_on`, `find_all`, and `has_content?`. A file without its forwarding does not stand, and the run stops. A name whose alias the locked body does not write is left untyped.
- `capybara_conformance.rb` runs in the target's bundle (`on: :target`), where the shop holds no Capybara. It loads Capybara alone, drives `rack_test` against a one-page Rack app, and hands the contract what each call returned and the public methods of the four classes. Where the bundle holds no Capybara, or other files than the locked ones, it runs nothing and the contract writes nothing.
- The contract stops the run when a call returned another class than `OBSERVED` says.

## Why it is right

`Capybara.lean` gives each method the kind of its normal return (`result`), and a checker, `returns`, that accepts a written return only when it is that kind (`returns_is_result`). `answers` says that a class that did not include the DSL answers none of these names (`plain_answers_nothing`), and that a name the conformance did not list is not answered.

`certify` in `capybara.rb` decodes the return of each typed DSL method from the written RBS and hands it to `returns`, and states that this run's DSL answers `visit` and not `visitt`.
`capybara_certificate_test.rb` shows that Lean refuses a return the RBS changed, and one the generator turned untyped.
`examples` accepts the calls the conformance ran and refuses `visitt`, a `fill_in` without `with:`, a `visit` with two arguments, and two wrong result types.

## What it assumes

- The test helper includes `Capybara::DSL` in `ActionDispatch::IntegrationTest`.
- The returns are those of `rack_test` for the locked Capybara.
- `visit` returns the driver's result and `within` returns its block, so both stay untyped.

# Redirect assertions

`assert_redirected_to` in an integration test: a string or a pattern and a status, returning true.

## What it writes

- For an application with integration tests, `assert_redirected_to` takes a `String` or a `Regexp`, with an optional message, a `status:` keyword, or a hash with `status:` and an optional message, and returns `true`.
- The status is an `Integer` or a `Symbol`.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack: `assert_redirected_to` asserts the response status, returns true when the destination matches the location, and otherwise asserts with `===`.
- Rack's `redirection?` is a status from 300 to 399, and Minitest's `assert` returns true.
- `redirect_assertions_conformance.rb` runs the assertion in an integration test of the booted application on responses of its own, with each status a redirect can give: in its three forms, with another destination, and with no status.

## Why it is right

`RedirectAssertions.lean` says what the assertion decides: the destination must match, and the status must be the one asked for or, with none asked for, a redirection.
`default_assertion_refuses_success` says the default check refuses 200, which a redirect can assign.
`checkAssertion` accepts an observed response only when the check with no status passed exactly as the model says and the check with its own status passed, and `accepted_default_is_redirection` proves that a default check that passed was on a redirection.

`certify` in `redirect_assertions.rb` holds the written method to its three overloads and hands Lean each response the conformance asserted on.
`redirect_assertions_certificate_test.rb` shows that Lean refuses a default check that passed on a success or failed on a redirection, and that Ruby refuses another set of overloads.

## What it assumes

- The standard response assertions run after a request.

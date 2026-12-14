# Assertion calls

The match and collection assertions of a test: `assert_match`, `assert_empty`, `assert_includes`, and `assert_no_match`.

## What it writes

- `Minitest::Assertions#assert_match` takes a Regexp or a String and a String or nil, and gives `MatchData`. A String pattern is escaped before it matches.
- `assert_empty` takes any value and gives `true`. A value with no `empty?` fails the assertion.
- `assert_includes` takes a collection with an `include?` that accepts the element, and gives `true`.
- `ActiveSupport::TestCase#assert_no_match`, the Rails alias of `refute_match`, takes the same as `assert_match` and gives `true`.

The signatures of the other test helpers ([assertions](../../activesupport/assertions/README.md)) leave these four out, so this contract writes them.

## What it stands on

- The marker lines of `stands_on` in the locked minitest (`assert_match`, its escape of a String, its match and `Regexp.last_match`, and the operators of `assert_empty`, `assert_includes`, and `refute_match`) and in activesupport (the alias of `assert_no_match`).
- `assertion_calls_conformance.rb` runs on the archives: the locked minitest and activesupport, and the locked dependencies of activesupport, are installed for a child Ruby. It checks that each assertion runs the method of the locked Minitest, and that `assert_no_match` is the Rails alias. It calls each assertion with values that pass and with values that fail, and notes what each gave when it passed and that each raised when it failed.
- The contract writes nothing when the conformance did not run, or when other files were loaded than the ones it stands on. It stops the run when an assertion gave another outcome.

## Why it is right

`AssertionCalls.lean` models what an assertion does: it gives back a value when it passes and raises when it fails.
`checkAssertion` accepts a row only when the pass gave a value, the failure raised, and the written return type stands for the value of the pass. `accepts_iff` says that for every row, and `match_data_is_not_boolean` shows that an `assert_match` written to give `true` is refused.

`certify` in `assertion_calls.rb` hands `checkAssertion` one row for each assertion: what the conformance saw it give when it passed and when it failed, and the return type as the signatures of the run hold it.
`assertion_calls_certificate_test.rb` shows that Lean refuses an `assert_match` written to give `true`, and a failure that did not raise.

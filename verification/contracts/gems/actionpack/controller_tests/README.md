# Controller tests

The request helpers of `ActionController::TestCase`: `get`, `post`, `patch`, `put`, `delete`, and `head` in a controller test.

## What it writes

- For an application with a direct subclass of `ActionController::TestCase`, each helper takes an action (`Symbol` or `String`) and the keywords of `process` but `method`: `params:`, `session:`, `body:`, `flash:`, `format:`, `xhr:`, and `as:`.
- The value each keyword takes is a hypothesis from the arguments tests write, as in the integration contract. `params:` takes the request values that a test writes: strings, numbers, booleans, nil, and arrays and hashes of them.
- The result stays untyped: `process` returns the test response, whose class is not declared yet.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack: `TestCase` includes `Behavior`, the line of `process` with its keywords, and each helper calling `process` with its own HTTP method and the rest of its keywords.
- The keywords are read from the marker line of `process`, so a lock whose `process` takes other keywords does not stand.
- The conformance sends each request to its own controller and checks its HTTP method and request values.

## Why it is right

`ControllerTests.lean` says what a helper takes: `helperKeywords` is the keywords of `process` but `method`, and three theorems say that it leaves out `method`, keeps every other keyword, and adds none.
`checkHelper` accepts the keywords written for a helper only when they are those keywords, and `accepted_helper_is_process_but_method` proves that for every list.

`certify` in `controller_tests.rb` hands Lean the keywords of `process` from the report and the keywords of each helper decoded from the written RBS.
`controller_tests_certificate_test.rb` shows that Lean refuses a helper that lost a keyword, one that takes `method`, and a `process` with another keyword.

## What it assumes

- The test case is the standard Rails controller test case.
- The helpers return normally for standard request values.

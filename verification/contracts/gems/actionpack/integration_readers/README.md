# Integration test readers

The runner creates a session and forwards missing names the session answers.
The contract names only `request` and `response`, on the runner itself, so an
integration test and a request spec group, which both include it, answer them. Each needs a live Ruby
attribute reader of the same name on the session. The runner's forwarding
methods and session creation must still have their reviewed bodies.

The conformance uses its own Rack application. It checks both names before
a request, after a request, and after a reset, and once more on a class that
only includes the runner. The results stay untyped
because the contract cannot tell which request ran before a read.

## What Lean proves

`IntegrationReaders.lean` models the runner's `method_missing` and `respond_to_missing?` over its session's public methods, the session that `@integration_session ||=` makes once, and what a request, a read, and `reset!` do to it.

- `answers_exactly_the_session_names`: the runner answers a name exactly when its session's public methods hold it, so the names the gem declares reach the session's methods.
- `one_session`: without `reset!`, every call reaches the one session the runner made first.
- `reads_follow_the_session`: `request` and `response` read what the last request of that session set.
- `nil_before_a_request` and `nil_after_reset`: before the first request and after `reset!` both are nil, which is why the results stay untyped.
- `agrees_sound`: the checker that `certify` asks about one run holds the names the conformance saw answered to the names the gem declares.

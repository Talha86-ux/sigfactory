# Rate limit

`rate_limit` on a controller: it registers a `before_action` that builds a
cache key from the scope, an optional name, and the identity `by` gives,
increments that key in the store, and runs `with` when the count exceeds
`to`. The default `with` raises `ActionController::TooManyRequests`.
The `by:` and `with:` lambdas, and the Symbol form of each, run with the
controller as self.

## What it writes

- `ActionController::TooManyRequests`, the error the default `with:` raises.
- The pipeline already writes each controller's `rate_limit` overloads
  (`by:` and `with:` as a lambda whose self is that controller, or as a
  Symbol). This contract certifies those overloads against the behaviour
  it observed; it does not write them again.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack:
  `rate_limit` installs a `before_action` that calls `rate_limiting` with
  the scope defaulting to `controller_path` and `with` defaulting to a
  lambda that raises `TooManyRequests`; `rate_limiting` evaluates
  `by`, builds the cache key, increments the store, and runs `with` when
  the count exceeds `to`.
- Active Support's memory store increments a key and returns the count.
  The memory store prepends Active Support's local cache strategy, whose
  `increment` answers first and returns what the memory store's returns,
  with a local cache or without; its body is reviewed too, so the check of
  the active definitions counts the memory store's def as the one that runs.
- `rate_limit_conformance.rb` runs `rate_limiting` on a controller of the
  locked gems with named and unnamed keys, counts at and above the limit,
  a store that returns nil, Symbol forms of `by:` and `with:`, and
  lambdas whose self is the controller. It also runs an action of a
  controller that calls `rate_limit` with no `with:`: the first request
  reaches the action, and the second raises `TooManyRequests` from the
  default.

## Why it is right

`RateLimit.lean` says how the cache key is built, when a count exceeds the
limit, that a missing count does not, that a limited request runs `with`,
and that both callables run on the controller.
`certify` hands Lean each key and outcome the conformance saw, that the
default `with` raised, and that each written overload names the controller
as the self of `by:` and `with:`.
`rate_limit_certificate_test.rb` shows that Lean refuses a wrong key, a
wrong outcome, a limited request that did not raise, and a signature whose
lambda self is the class.

## What it assumes

- Controllers keep the ordinary request and cache store Rails gives them.
- No application code replaces `rate_limit` or `rate_limiting`.

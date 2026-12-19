# Custom matchers

A top-level call on RSpec::Matchers names a method that examples can call.
The signature accepts the arguments and block and leaves the result untyped.
The reader checks the DSL methods in the helper process. It reads a literal
name from the spec without evaluating any spec code.

The declaration runs on the singleton class of one matcher. A helper
defined there belongs to that matcher. The match and failure message
wrappers call the user methods in an included module with the matcher
as self. The check uses a fresh matcher and never runs an app's spec.

## What Lean proves

`CustomMatchers.lean` models the self of each block of a definition, and a matcher as a function from the actual value to whether it matches.

- `blocks_run_on_the_matcher`: for every app, the declaration block runs on the matcher's singleton class, and the match and failure message blocks on the matcher.
- `negated_is_not` and `negated_twice_is_the_base`: a negated matcher gives the negation of its base for every value.
- `agrees_sound`: the checker that `certify` asks about one run holds that the defined matcher matched, the negated one matched another value, and the blocks ran on those receivers.

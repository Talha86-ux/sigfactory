# Cable assertions

The broadcast assertions of Action Cable's test helper: `assert_broadcasts`, `assert_no_broadcasts`, and `assert_broadcast_on`.

## What it writes

- `ActionCable::TestHelper#assert_broadcasts` takes a stream name and a count, `assert_no_broadcasts` a stream name, and `assert_broadcast_on` a stream name and any data. Each takes an optional block and gives `true`.
- `ActionCable::TestCase` is an `ActiveSupport::TestCase` that includes `ActionCable::TestHelper`.

Where turbo-rails is locked, [turbo_test_helper](../../turbo-rails/turbo_test_helper/README.md) adds the helper to every `ActiveSupport::TestCase`.

## What it stands on

- The marker lines of `stands_on` in the locked actioncable (the count with and without a block, the restore of the earlier messages, the payload check, the test adapter that keeps each broadcast, and the test case that includes the helper) and in minitest (`assert_equal`).
- `cable_assertions_conformance.rb` runs on the archives: the locked minitest and actioncable, and the locked dependencies of actioncable, are installed for a child Ruby. It checks that each assertion of `ActionCable::TestCase` runs the method of the locked helper. Then it runs the ten cases of `broadcasts.rb` on the test adapter: counts with no block, counts during a block (one that sends to another stream too), a payload with and without a block, and three that fail. For each case it notes the count the assertion expects and the messages before and after the call, or the messages that carry the data, and what the assertion gave.
- The contract writes nothing when the conformance did not run, or when other files were loaded than the ones it stands on. It stops the run when a case gave other values than `CASES`.

## Why it is right

`CableAssertions.lean` models the assertions. `checkRow` accepts a count case only when the assertion passed exactly where the count it expects is the messages that it counts (with a block, the messages after the block less the ones before), and a payload case only when it passed exactly where a message carries the data. `count_passes_exactly`, `payload_passes_exactly`, and `delta_does_not_count_prior_messages` say that for every value. `checkWritten` accepts a written assertion that gives `true` and takes an optional block.

`certify` in `cable_assertions.rb` hands `checkRow` each case that the conformance saw, and `checkWritten` the return type and the block of each assertion as the signatures of the run hold them.
`cable_assertions_certificate_test.rb` shows that Lean refuses a changed case, a changed return, and a block written as required.

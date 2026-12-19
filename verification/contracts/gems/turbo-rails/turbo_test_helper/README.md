# Turbo test helper

Where turbo-rails is locked, every `ActiveSupport::TestCase` has the broadcast assertions of Action Cable.

## What it writes

- `ActiveSupport::TestCase` includes `ActionCable::TestHelper`.

It writes only where [cable_assertions](../../actioncable/cable_assertions/README.md) wrote in the same run, because the include names the module that contract writes.

## What it stands on

- Three facts that it reads from the tree of the locked files on each run, because they sit in class bodies and blocks that no method holds:
  - `ActiveSupport::TestCase` runs the load hooks named `active_support_test_case` on itself.
  - Turbo's engine includes `Turbo::Broadcastable::TestHelper` in one place: in an initializer, in the load hook of Action Cable, in the load hook of the test case, where Active Job is defined. The contract reads everything that stands around the include. An engine that adds a condition, drops one, or includes the helper in a second place gives another reading, and the contract then writes nothing. So it names no release of turbo-rails.
  - `Turbo::Broadcastable::TestHelper` is a concern that includes `ActionCable::TestHelper` in the class that includes it.
- One line each of actioncable and minitest, in methods on the reviewed list, which the conformance runs.
- `turbo_test_helper_conformance.rb` runs on the archives: the locked turbo-rails, actioncable, and minitest, and the locked dependencies of actioncable and turbo-rails, are installed for a child Ruby. It does not require turbo-rails, which needs a booted application: it loads Turbo's stream name module and test helper from the installed gem into stand-in `Turbo` and `Turbo::Streams` modules. It checks that a test case that includes Turbo's helper gets the assertions from `ActionCable::TestHelper`, and runs the ten cases of the cable assertions on it.
- The contract writes nothing when the conformance did not run, or when other files were loaded than the ones it stands on. It stops the run when a case gave other values than the cable assertions are written for.

## Why it is right

The contract writes one include. What the included assertions give, Lean decides for the cable assertions of the same run, and this contract's certificate decides the cases Turbo's helper gave with the same model.

## What it assumes

- The test suite loads Active Job, as Rails does, so the engine runs the include.
- The test process loads Action Cable's server class before a test runs, as drawing the routes of an application that mounts the cable does. The engine waits for that load hook, and no conformance boots the application to see it run.

## What Lean proves

`TurboTestHelper.lean` models the conditions around the engine's include, and the concern's include of the cable assertions.

- `includes_iff_every_condition`: for every app, the include runs exactly when every condition around it holds.
- `the_two_assumptions_decide_it`: with the initializer and the test case's load hook run, the include rests on the two values the contract assumes, Action Cable loaded and Active Job defined.
- `the_cable_assertions_come_with_it`: once the helper is included, the test case holds `ActionCable::TestHelper`.
- `agrees_sound`: the checker that `certify` asks about one run holds that every case of the cable assertions ran through Turbo's helper. Each case is decided with `checkRow` of `CableAssertions.lean`.

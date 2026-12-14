# Turbo test helper

Where turbo-rails is locked, every `ActiveSupport::TestCase` has the broadcast assertions of Action Cable.

## What it writes

- `ActiveSupport::TestCase` includes `ActionCable::TestHelper`.

It writes only where [cable_assertions](../../actioncable/cable_assertions/README.md) wrote in the same run, because the include names the module that contract writes.

## What it stands on

- The marker lines of `stands_on` in the locked turbo-rails (the engine includes `Turbo::Broadcastable::TestHelper` in test cases where Active Job is loaded, and that helper includes `ActionCable::TestHelper`), and one line each of actioncable and minitest, which the conformance runs.
- The engine file of one release only: its digest is `ENGINE_SHA256`, and another engine file stops the contract. The markers do not yet say when the engine runs the include.
- `turbo_test_helper_conformance.rb` runs on the archives: the locked turbo-rails, actioncable, and minitest, and the locked dependencies of actioncable and turbo-rails, are installed for a child Ruby. It does not require turbo-rails, which needs a booted application: it loads Turbo's stream name module and test helper from the installed gem into stand-in `Turbo` and `Turbo::Streams` modules. It checks that a test case that includes Turbo's helper gets the assertions from `ActionCable::TestHelper`, and runs the ten cases of the cable assertions on it.
- The contract writes nothing when the conformance did not run, or when other files were loaded than the ones it stands on. It stops the run when a case gave other values than the cable assertions are written for.

## Why it is right

The contract writes one include. What the included assertions give, Lean decides for the cable assertions of the same run, and this contract's conformance shows that Turbo's helper gives the same cases. So there is nothing more of this run for Lean to decide, and the contract has no `certify`.

## What it assumes

- The test suite loads Active Job, as Rails does, so the engine runs the include.

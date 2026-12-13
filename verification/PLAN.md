# Verification plan

Read [the research goals](../docs/goals.md) for the destination and [the repository skill](../.agents/skills/railscan-lean-verification/SKILL.md) for the procedure.

## Current decision

Move the main target to Campfire at commit `8a58768` (see [the research goals](../docs/goals.md#target-application)). Keep the shop smoke run as the regression fixture, and keep every shop replay passing.

Grow the contracts one method at a time, in the shape of [the status code contract](web/README.md#status-codes-from-rack-symbols): pin the archived method by digest, observe its outcomes, model the body in `lean/`, certify the emitted RBS against the observation, and run Steep on the same callers with the untyped signature and with the contract. Choose each method from what Campfire calls.

## Campfire

Read on 2026-12-13 from a fresh clone at `8a58768`, without a boot:

- `.ruby-version` says 4.0.10. The bundle installs on Ruby 3.4.10 with Bundler 4.0.13, the version the lock names.
- The lock has no `CHECKSUMS` section, and five sources are git revisions: rails `439aad5`, turbo-rails, importmap-rails, propshaft, and surfguard. The inventory and `application/portable_check.sh` refuse a lock without checksums, so Campfire needs another trust anchor: the SHA-256 that RubyGems publishes for each gem, and the commit of each git source.
- The RBS collection needs `ractor-dispatch` 0.3.0 ignored in `rbs_collection.yaml`.
- Campfire's controllers pass a status Symbol to `head` or `status:` on 34 lines. `app/controllers/users/push_subscriptions_controller.rb:15` passes `:unprocessable_entity`, which `Rack::Utils.status_code` takes with a warning. Rails at `439aad5` maps it to `:unprocessable_content` in `ActionDispatch::Response.rack_status_code` first when rack is 3.1 or later, so that call does not warn. A boot of a copy in the test environment returns 422 for it with no warning. The Rails layer admits one more name than the Rack contract.
- The owner agreed on 2026-12-13 that Campfire may be booted to observe it: a copy of the pinned commit, in the test environment, with its own database (`bin/rails db:prepare`). The clone itself stays unchanged. Other real applications stay static input only.

## Last run

Ruby 3.4.10, Lean 4.24.0, rbs 4.2.0, Steep 2.1.0, the shop lockfile with its 66 checksummed archives and the Bundler 4.0.18 archive.

The handoff reproduced:

- `bash verification/lean_smoke.sh <cache> <run>/smoke` emitted 33 dependency declarations, rejected 8, and left 780 uninferred. Steep checked 36 positive cases and rejected 74 negative cases.
- The generated `Certificates.lean` replayed on its own. A copy with a changed `runtime.json` stopped at `Stale runtime`. A copy whose RBS moved the projected slot, with its digest updated, failed `decide` in Lean.
- `bash verification/check.sh` and the verification tests pass.

The first new contract, `Rack::Utils.status_code`, passes with `bash verification/web/status_code_check.sh <cache> <run>/status_code`:

- The claim is `(::_ToI | <the 60 table names>) -> ::Integer`. `:nope` breaks the wider `(Symbol) -> Integer`: it raises `ArgumentError`.
- Lean proves that every admitted argument returns an Integer without a warning, that the RBS literals equal the table keys, that the model predicts all 72 observed calls, and that `:nope` and `:not_a_status` raise. The theorems use no `sorry` and no axiom beyond `propext` and `Quot.sound`.
- On the same two probe files, the untyped signature gives 0 errors and 7 unchecked calls. The contract gives 5 errors, one on each negative line, and 0 unchecked calls.
- The remaining premises: `to_i` returns an Integer, `is_a?` and `Symbol#to_i` are not redefined, and the table does not change after load. The `module_function` instance method and the Rails callers through Action Dispatch are not covered.

`bash verification/shop/shop_check.sh` stops in `shop/runtime.rb` at line 46: the generated `Order#customer` is `() -> ::Customer`, and the booted shop shows `nil` for an order without a customer. The required-association rule has to decide that case before the full shop run can pass again.

## Next exit test

1. Let the inventory pass on Campfire: it reads all 144 anchored packages and stops only on two ERB templates in jbuilder ([notes](dependencies/README.md#anchoring-a-lock-without-checksums)).
2. Run the static portable check on Campfire with the generated dependency RBS, and record the diagnostics and the calls with an `untyped` receiver.
3. Write the Rails layer contract of a status Symbol: `ActionDispatch::Response.rack_status_code`, which `head` and `status=` call. Check the Campfire call sites with the contract.
4. Decide `Order#customer` against the booted shop and get `shop_check.sh` to pass again.

Keep absent, rejected, or unsupported entries visible, and update this plan when a new rule has an exit test. Put detailed results in [the experiment notes](README.md).

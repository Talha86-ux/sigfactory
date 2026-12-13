# Verification plan

Read [the research goals](../docs/goals.md) for the destination and [the repository skill](../.agents/skills/railscan-lean-verification/SKILL.md) for the procedure.

## Current decision

Use the shop smoke run as the first handoff. It inventories the entire locked cache and generates contracts from the selected Rack and Rake entry points. The Rake argument projection connects an observed method, an emitted signature, and an independently replayable Lean certificate. Keep full application diagnostics available through the portable run.

Grow the dependency contracts one uninferred method at a time, in the shape of [the status code contract](web/README.md#status-codes-from-rack-symbols): pin the archived method by digest, observe its outcomes in the shop bundle, model the body in `lean/`, certify the emitted RBS against the observation, and run Steep on the same callers with the untyped signature and with the contract.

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

1. Pick the next uninferred dependency method whose result type depends on a table or a branch, as `status_code` does. Write the claim, the input that breaks it, and the done criteria before any code.
2. Pass the same five checks as `status_code_check.sh`: the archive digest, the observation, the Lean model and certificate, a stale or widened copy that fails, and the Steep diagnostic diff on the same callers.
3. Decide `Order#customer` against the booted shop and get `shop_check.sh` to pass again.

Keep absent, rejected, or unsupported entries visible, and update this plan when a new rule has an exit test. Put detailed results in [the experiment notes](README.md).

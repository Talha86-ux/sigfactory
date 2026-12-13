# Verification plan

Read [the research goals](../docs/goals.md) for the destination and [the repository skill](../.agents/skills/railscan-lean-verification/SKILL.md) for the procedure.

## Current decision

Move the targets to Writebook at `45422f2` and Campfire at `8a58768` (see [the research goals](../docs/goals.md#target-applications)). The first milestone is on Writebook. Keep the shop smoke run as the regression fixture, and keep every shop replay passing.

Grow the contracts one method at a time, in the shape of [the status code contract](web/README.md#status-codes-from-rack-symbols): pin the archived method by digest, observe its outcomes, model the body in `lean/`, certify the emitted RBS against the observation, and run Steep on the same callers with the untyped signature and with the contract. Choose each method from what Writebook calls, then check it on Campfire.

## Writebook

Read and booted on 2026-12-13 from a fresh clone at `45422f2d243e364d9ec69baae28eafca5f330164`:

- `.ruby-version` says 3.4.13; the bundle installs and boots on Ruby 3.4.10 with Bundler 2.5.18, the version the lock names. A copy in the test environment boots with 27 Active Record classes.
- The lock has no `CHECKSUMS` section. `anchor_lock.rb` anchors 118 packages by RubyGems and 14 by git: the 13 Rails gems at `439aad5` and useragent. The inventory reads all 132, with 59523 public candidates, and lists the two jbuilder ERB generator templates apart from parse errors.
- The controllers pass a status Symbol to `head` or `status:` on 41 lines, 6 of them `:unprocessable_entity`.
- The same boot rule holds as for Campfire: a copy of the pinned commit, in the test environment, with its own database.
- Baseline, 2026-12-13, railscan `717764f` and scarp 0.1.0, on the 117 files under `app` and `lib`. `scarp stats --format=csv` counts the calls per file:

  | Signatures | Typed calls | Untyped calls | All calls |
  | --- | --- | --- | --- |
  | none (no collection, no `sig/`) | 301 | 1646 | 3308 |
  | `railscan init` (collection and `sig/railscan/`, 20 models) | 2360 | 888 | 3322 |

  `railscan check --no-baseline` reports 34 diagnostics. The two runs count 14 calls apart in all; the cause is not read yet.

- The static portable check passes on Writebook, 2026-12-13: `bash verification/application/portable_check.sh <copy> <cache> <run>/writebook-portable`, on a copy of the submodule with the anchored lock, in about 25 minutes. It reads 202 files under `app`, `lib` and `test` with the generated dependency RBS and no collection. From the schema and the models alone it types 9 models, 37 columns and 4 associations. It leaves 31 models unresolved: 20 for unsupported storage, 4 for explicit model definitions, 4 for unsupported options and 3 with no unique model.

  | Step | Errors | Warnings | Calls with an `untyped` receiver |
  | --- | --- | --- | --- |
  | core (schema and models) | 6729 | 6104 | 4233 |
  | generated dependency RBS | 6884 | 5783 | 4057 |
  | all steps | 5266 | 5504 | 3861 |

  The counts are distinct diagnostics. None of the shop's call contracts (routes, cookies, redirects, controller responses, model queries) accepts a Writebook call yet: each observation of the locked sources stops as unresolved, for example on a different loaded Active Record or a missing local identifier codec. The probes check 41 readers, 13 writes and 9 flow bindings, and every one of the 584 test bodies.

  With scarp (`Railscan::Project.open`) the same run takes 2 minutes instead of 25, with the same counts but for three places. Steep stopped with an internal error on 5 places in three helpers and reports them as `Railscan::NotChecked`; scarp checks them and reports nothing there. scarp numbers one type variable differently (`T(5)` for `T(14)`). The third place, the writer of `@id_counts[base_id] += 1` in `lib/markdown_renderer.rb:30`, was railscan's reading of scarp's document, and now sits at column 18 with either checker.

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

The first milestone, on Writebook:

1. Done: the inventory reads all 132 anchored packages. The two ERB templates in jbuilder's generators are listed as `generator_templates`, not as parse errors.
2. Done: the static portable check passes on Writebook ([numbers](#writebook)). Next, make the shop's call contracts accept Writebook's own calls, starting with the unresolved observations.
3. Done on Writebook: [the Rails layer contract of a status Symbol](web/README.md#status-codes-through-rails) for `rack_status_code` and `head`. Writebook's 27 `head` calls pass and its own diagnostics do not change. Run the same check on Campfire. The `status:` option of `render` stays unchecked, because the collection types `render`'s options as `untyped`.
4. Decide `Order#customer` against the booted shop and get `shop_check.sh` to pass again.

Keep absent, rejected, or unsupported entries visible, and update this plan when a new rule has an exit test. Put detailed results in [the experiment notes](README.md).

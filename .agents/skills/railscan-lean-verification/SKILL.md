---
name: railscan-lean-verification
description: Recover and verify Ruby and Rails types in railscan. Use when choosing a type recovery experiment, modeling a contract in Lean 4, replaying Ruby or Rails counterexamples, or validating generated RBS and measuring coverage in Steep.
---

# Verify type recovery in railscan

Work from the railscan root. Read [the repository instructions](../../../AGENTS.md), [the research goals](../../../docs/goals.md), and [the current decision](../../../verification/PLAN.md). Check the working tree and preserve existing changes. The main target is Campfire at its pinned commit (see [the target](../../../docs/goals.md#target-application)); choose each contract from what Campfire calls, and report progress on Campfire. The shop fixture is the regression fixture: run the smoke run below after a change, and keep its replays passing. Boot Campfire only in a copy of the pinned commit, in the test environment, as [the plan](../../../verification/PLAN.md#campfire) says. Read any other application as static input only, and run executable reproducers for it in the shop or a synthetic application.

## Reproduce an existing result on the shop

Run the commands from the repository root. Use Ruby 3.4, the Bundler versions from the two lockfiles, and Lean 4.24.0 on `PATH`. Install the verifier and fixture bundles separately. For a separate checkout, give the receiving agent the matching `verification/` sources, including any uncommitted experiments it needs to reproduce. Keep run output under `tmp/`.

~~~sh
BUNDLE_FROZEN=true bundle install
(cd test/fixture/shop && BUNDLE_FROZEN=true bundle install)
lean --version

mkdir -p tmp
run=$(mktemp -d "$PWD/tmp/lean-verification.XXXXXX")
bundle exec ruby verification/dependencies/cache_shop.rb "$run/cache"
bash verification/lean_smoke.sh "$run/cache" "$run/smoke"
~~~

Use an existing verified shop cache in the last command to reuse downloads. The cache fetcher uses the fixture lockfile and SHA-256 checksums. Choose a cache for the Ruby platform in use and keep the lockfiles intact if setup fails. A native archive or installation may require a compatible Ruby build, headers, and compiler.

The smoke run inventories the shop lockfile, loads selected Rack and Rake entry points from verified packages, and requires at least one emitted dependency method. The isolated pipeline compiles the Lean certificates and checks valid and invalid Steep callers. The portable pipeline then checks the shop with the generated dependency RBS. Start with `dependencies/coverage.json`, `dependencies/sig/evidence.json`, `dependencies.log`, and `portable/portable.json` inside the output directory. The shop's regular collection-backed tests are a separate suite.

When adapting the smoke plan, keep a method that returns one of its arguments unchanged. The current isolated runner expects an argument-projection certificate, and the Rake entry supplies that example.

The smoke run writes an argument-projection certificate for the Rake example. Replay it independently against the Lean model using the `run` directory from the commands above.

~~~sh
(
  set -eu
  proof=$(mktemp -d "$run/proof.XXXXXX")
  lean -o "$proof/Projection.olean" verification/lean/Projection.lean
  LEAN_PATH="$proof" lean "$run/smoke/dependencies/Certificates.lean"
)
~~~

To check that the extractor rejects stale evidence, add a newline to a copy of the captured runtime file. The certificate generator should exit with `Stale runtime`.

~~~sh
(
  set -eu
  deps="$run/smoke/dependencies"
  stale=$(mktemp -d "$run/stale.XXXXXX")
  mkdir "$stale/sig"
  cp "$deps/runtime.json" "$stale/runtime.json"
  cp "$deps/sig/evidence.json" "$deps/sig/readers.rbs" "$stale/sig/"
  printf '\n' >> "$stale/runtime.json"
  if bundle exec ruby verification/returns/projection_certificates.rb "$stale" > "$stale/replay.log" 2>&1; then
    exit 1
  fi
  grep -Fx 'Stale runtime' "$stale/replay.log"
)
~~~

## Set up Campfire

Clone Campfire at the pinned commit outside this repository, and leave the clone unchanged. Make changes for a run, such as the Ruby version, in a copy.

~~~sh
git clone https://github.com/basecamp/once-campfire.git /tmp/oss/campfire
git -C /tmp/oss/campfire checkout --detach 8a58768
cp -r /tmp/oss/campfire /tmp/oss/campfire-run
cd /tmp/oss/campfire-run
echo 3.4.10 > .ruby-version
gem install bundler -v 4.0.13
BUNDLE_PATH=/tmp/oss/bundle BUNDLE_FROZEN=true bundle install
BUNDLE_PATH=/tmp/oss/bundle RAILS_ENV=test bin/rails db:prepare
~~~

The lock has no checksums and takes five gems from git. [The plan](../../../verification/PLAN.md#campfire) lists what this changes for the inventory. For an RBS collection, ignore `ractor-dispatch` in `rbs_collection.yaml`.

Record each Campfire result as one record per unit, one item per line, so the counts in [the goals](../../../docs/goals.md#target-application) can be made from it.

## Run one iteration

1. **Choose a concrete gap.** Start from a missing call, an unexpected diagnostic, or an unresolved entry in `coverage.json`. Find the nearest generator, replay, and certificate in [the verification notes](../../../verification/README.md). Record the baseline, including the checked file set and tool versions.
2. **State a falsifiable contract.** Name the owner, receiver and argument domain, result on normal completion, failure cases, and relevant version or platform. For a dependency, locate the implementation in the checksum-verified archive. Compare it with the live method's owner, source location, arity, and dispatch where observable. For an application rule, use the parsed body, schema, and already supported signatures.
3. **Specify and replay independently.** Model the rule in a small `.lean` file. Where the evidence supports an executable check, prove what its acceptance implies for the declarative property. Name the assumptions about Ruby, and add no `sorry`, `admit`, or custom axioms. Replay ordinary calls and a counterexample in Ruby or Rails.
4. **Validate evidence against the actual inputs.** Check the active method and its source, then reparse the generated RBS and compare actual types with the recorded facts. Exercise a bad declaration and, where the rule depends on coverage or freshness, a missing or stale fact. Preserve the reason for unsupported cases.
5. **Exercise the checker and measure the complete run.** Run the focused replay and affected pipeline. Test valid and invalid Steep callers. Add pinned Scarp or RBS::Test observations when the claim spans those tools. Compare distinct diagnostics by path, line, column, severity, code, and message on the same files with the same inputs. Explain changes and keep raw counts where available.
6. **Record the result.** Update [the plan](../../../verification/PLAN.md) with the remaining assumptions, next priority, and its exit test. Put substantial findings and replay commands in [the experiment notes](../../../verification/README.md). Record any check that could not run and what blocked it.

Keep declarations grounded in evidence. Record unknowns and excluded cases with a reason. Keep Lean and replay tooling under `verification/` unless the task calls for a product change. Use the conventions in [AGENTS.md](../../../AGENTS.md) for changes that reach `lib/`.

## Choose a verification command

| Task | Command or starting point |
| --- | --- |
| Core Lean models and Ruby replays | `bash verification/check.sh` |
| Ruby tests for verification | `bundle exec ruby -e 'Dir["verification/*/*_test.rb"].sort.each { |file| require_relative file }'` |
| Dependencies from a locked archive closure | See [the archive replay recipe](../../../verification/dependencies/README.md#replaying-a-locked-archive-closure) for the inventory, JSON entry-point plan, and command. |
| Static check of another Rails application | See [the portable check recipe](../../../verification/application/README.md#static-evaluation-on-another-rails-application) for the required cache and optional dependency bundle. |
| One dependency method, end to end | `bash verification/web/status_code_check.sh <cache> <new output directory>` checks `Rack::Utils.status_code`: archive digest, observation, Lean certificate, and the Steep diff on the same callers. See [the notes](../../../verification/web/README.md#status-codes-from-rack-symbols). |
| Model-reader inference example | [The generator](../../../verification/models/portable_reader_expressions.rb), [Ruby replay](../../../verification/models/reader_expression_replay.rb), and [Lean model](../../../verification/lean/ReaderExpression.lean) show how to keep a nullable failure visible while recovering the normal result. |

## Share evidence with an oracle or a refactoring validator

- Give a one-sentence claim, its prerequisites, and the unresolved cases.
- Include the source revision, locked gem and platform, method owner and instance or singleton kind, source span or digest, relevant Ruby and emitted RBS, and the replay command.
- Share the Lean theorem and generated certificate, the recorded Ruby behavior, and the checker results as distinct evidence. Include a passing control and a runnable failure or unsupported case.
- For an edit, include the actual before-and-after Ruby and RBS. Identify which recovered type premises the receiving validator must check and which runtime observations its preservation claim needs.
- Report coverage before and after, along with checks that still need evidence. Share Campfire results with the pinned commit. Keep reports on other applications local.

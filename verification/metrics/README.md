# Daily metrics

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

Once a day, [the metrics workflow](../../.github/workflows/metrics.yml) measures how far the Lean models reach and how much of each target application sigfactory can type, in the order of [the research goals](../../docs/goals.md#target-applications): CodeTriage, then Writebook. Lobsters and Campfire join when their turn comes. Fizzy is tried on a local copy only, and its numbers are not published.
It appends one JSON line per target to `history.jsonl` on the `metrics` branch and publishes a chart and three badges to GitHub Pages.
No number is committed to `main`, so a change to `main` never has to update one.
The numbers each run of the Targets workflow keeps for each target, and why this workflow stays for now, are in [docs/metrics.md](../../docs/metrics.md).

## What one line holds

| Field | Meaning |
| --- | --- |
| `at`, `sigfactory` | When the run measured, and the sigfactory commit it measured |
| `target` | The target application and its pinned commit |
| `versions` | Ruby, Lean, scarp, and `collection`: the gem_rbs_collection revision the run used, or `none` from the run of 2026-12-14 on, when `sigfactory init` stopped writing a collection. A number that moves with only these changed comes from a tool, not from sigfactory |
| `lean.models`, `lean.theorems`, `lean.sorry`, `lean.axioms` | Files in `lean/`, the theorems and lemmas in them, and the `sorry` and `axiom` declarations among them |
| `lean.stages` | Each model by the furthest step it reached: `modeled` (only proved), `conformed` (a Ruby script compares its output with CRuby), `certified` (a Ruby script writes a Lean file from an observed run that imports the model). The step is read from the scripts, not written down. For the model of a folder contract it is read from the folder and the head: `certified` when the contract has a `certify`, `conformed` when its conformance runs the cases the model prints |
| `lean.build` | Whether `check.sh` built the models and ran their conformances on this run |
| `features` | The Rails features in [`features/`](features) that the target calls under `app/` and `lib/`, by stage: `open` (no Lean model), `shop` (a model, checked on the shop fixture only), `target` (checked on this target). `calls` sums the call sites of each stage |
| `types` | The target's calls under `app/` and `lib/` after `sigfactory init`, from `scarp stats`: `typed`, `untyped`, `all`, and `unread`, the files the checker could not read. `null` when the run could not set up the target |
| `bump` | Only with `--bump`: the portable check on the pinned lock and on [a neighbour release](#a-neighbour-release), with no contract changed and no body accepted. The two Rails versions, and for each lock the errors and untyped calls of the last stage, the questions, the methods that stood on a conformance alone (`observed`), and the stops; then `untyped_added`, `errors_added`, and `stayed_typed`, which is 1.0 when no call became untyped and `null` otherwise, because the check prints no total of calls |
| `evidence` | Only with `--evidence DIR`, the evidence folder of a portable check: the conformances, how many were kept from an earlier run (`reused`), the states of the methods they ran, the largest closure, the methods that stood on a conformance alone (`observed`), and the stops ([`evidence_check.rb`](../dependencies/evidence_check.rb)). The daily workflow does not run the portable check yet, so it writes no `evidence` |
| `evidence.contracts` | Only with `--contracts LOCKFILE,CACHE` beside `--evidence`: one row a contract whose markers reach a method on that lock, weakest grade first. `grade` is `stopped` (its plan in the output folder is unresolved, with the reason, or a body it reads stands on nothing), `conformance` (a body it reads stands on a conformance alone), or `reviewed` (every body it reads is on the reviewed list); `reached` is the methods its markers reach, `run_by_conformance` how many of them a conformance it names ran, and `conformances` those conformances |
| `evidence.grades`, `evidence.reached`, `evidence.run_by_conformance` | The contracts at each grade, and the methods the contracts reach with the ones that need no reader after a release, each counted once: a method needs no reader when a conformance of every contract that reads it ran it (`method_review.rb observed`). The page shows the two as one share and the rows as a table |

## Add a feature or move it forward

A feature is one file in [`features/`](features), so two agents that add two features never touch the same file.

```yaml
feature: Status codes through head
calls: [head]
lean: [StatusCode]
checked_on: [writebook]
```

`calls` names the methods to count by name; `call_suffixes` counts every method that ends with a suffix, such as `_path`.
`lean` names the models in `lean/` that the contract rests on. `checked_on` names the targets whose own calls the contract was checked on.
When a contract is checked on a target, add its name (`codetriage`, `writebook`) to `checked_on` in the same commit.
A name is not a receiver: `find` on an Array counts as a finder call, and ERB is not read.

## Run it by hand

```sh
bundle exec ruby verification/metrics/measure.rb --target codetriage verification/targets/codetriage --detail
bash verification/metrics/types.sh verification/targets/codetriage "$run" "$run/stats.csv"
bundle exec ruby verification/metrics/measure.rb --target codetriage verification/targets/codetriage --stats "$run/stats.csv" > line.json
ruby verification/metrics/site.rb history.jsonl site
```

`--detail` prints the stage of every model and every feature. `types.sh` boots a copy of the submodule with a database of its own and needs Ruby 3.4.
`backfill.rb` writes a line for each past commit that changed `verification/`, with the Lean counts only.

## First measurement

On 2026-12-13, at sigfactory `ce581a6` with Ruby 3.4.10 and scarp 0.1.0, on Writebook `45422f2`:

- Lean: 58 models, 226 theorems, 0 `sorry`, 0 `axiom`. 46 models are certified, 5 conformed, 7 modeled.
- Features: Writebook calls 34 of the 36 features. 1 is checked on Writebook (status codes through `head`, 27 calls), 21 on the shop only, and 12 have no Lean model yet.
- Types: 2,360 typed and 888 untyped of 3,322 calls in 117 files, the same as the baseline in [the plan](../PLAN.md#writebook).

## CodeTriage

On 2026-12-13, at CodeTriage `b1041cb` with Ruby 3.4.10 and scarp 0.1.0: 2,114 calls in 70 files, 1,279 typed and 752 untyped (60% typed).
CodeTriage uses 28 of the 36 features. None is checked on CodeTriage yet, 18 are checked on the shop only, and 10 have no Lean model.
`types.sh` copies `config/database.ci.yml` to `config/database.yml`, and the workflow gives it Postgres 16 with the user and password that file names.
It loads the schema rather than running `db:prepare`, because CodeTriage's seeds enqueue jobs into Redis.

## Premises

`premises.rb` lists what each contract assumes about the locked code, read from the contract's source with Prism: a derived premise (named in `DERIVED_PREMISES`, read from the locked code at run time), a reviewed digest (a SHA-256 of a locked file), or a marker line (a line under a locked file's path, or in a `*MARKERS` or `*SOURCES` constant, or in a local `markers` list).
A marker line that sits in a method with a reviewed body counts as the kind `method`: `premises.lock.json` lists those methods, one a line, each with its marker texts, its claim, and its reviewed bodies ([how it is kept](../dependencies/README.md#reviewed-method-bodies)).
What stays a `marker` is a line in a class body, or a line that no reviewed method holds.
`ruby verification/metrics/premises.rb` prints the counts per file and the methods of the list, `--json` every premise, and `--check` compares two counts with `premises.ratchet.json`, which `check.sh` runs: the bare markers, and the listed methods that have no claim. Each may only go down.
`measure.rb` puts the four counts in each history line, and the page shows their shares.
A reviewed body can read a value that is set when the app runs, such as a table in a constant or an option of the library, and the types can differ with it.
So a contract with marker premises names those values in a `RUN_TIME_VALUES` constant, each with how its model holds it: `"argument"` (the model takes the value, read from the app), `"guarded: ..."` (the model takes one value for granted, and a check stops the contract when the app has another), `"assumed: ..."` (one value for granted, unchecked), or `"free: ..."` (no value changes what the contract types, and why).
An empty hash says that the methods read none. A contract class says the same with `at_run_time`, and names its conformances with `observed_by`. `--check` also fails when more contracts have no `RUN_TIME_VALUES` than the ratchet holds, and on an entry of another form.
A contract with marker premises also names the conformances that observe it, in an `OBSERVED_BY` constant, so that [a conformance can stand in place of a reader](../dependencies/README.md#a-conformance-in-place-of-a-reader) when a body changes. `--check` fails when more such contracts name no conformance than the ratchet holds (`unobserved`). On 2026-12-14, 15 contracts name their conformances and 18 name none yet.
On 2026-12-14: 2 derived, 18 digests, 507 markers held by a reviewed method, 87 bare markers; 288 methods on the list, 235 with no claim yet; 3 contracts name their run-time values (2 guarded, 4 free) and 30 name none yet.

## With and without the RBS collection

From 2026-12-14 the released gem's `init` writes no RBS collection, and `types.sh` measures an app with none. Up to that day both set up gem_rbs_collection; `TYPES_COLLECTION=gem_rbs_collection` still does, for the comparison below. The pipeline under `verification/` reads no collection: it writes the dependency signatures itself.

The typed calls under `app` and `lib` of the released gem on the day of the change, the last state with the collection first (Ruby 3.4.10, scarp 0.1.0, rbs 4.2.0):

| Target | Calls | With the collection | With none |
| --- | --- | --- | --- |
| CodeTriage `b1041cb` | 2,114 | 1,268 (60.0%) | 1,216 (57.5%) |
| Writebook `45422f2` | 3,322 | 2,353 (70.8%) | 2,140 (64.4%) |
| Lobsters `264d589` | 9,892 | 6,524 (66.0%) | 5,607 (56.7%) |

What the gem alone lost that day is what a contract or a candidate has to bring back: [the plan](../PLAN.md#the-released-gem-with-no-collection) lists it.

The table further down is an earlier comparison of the released gem with the collection and the pipeline with none.
Three scripts say what the collection adds, on the same Ruby files:

```sh
# The released gem with the collection: types.sh leaves the app in "$run/app".
TYPES_COLLECTION=gem_rbs_collection bash verification/metrics/types.sh verification/targets/codetriage "$run" "$run/stats.csv"
(cd "$run/app" && bundle exec scarp check --format=json --calls --output="$run/with.json")
# The pipeline with no collection: pipeline/run.sh leaves the folder in "$out/checked".
(cd "$out/checked" && scarp check --format=json --calls --output="$run/without.json")
ruby verification/metrics/call_gap.rb "$run/with.json" "$run/without.json" \
  --names collection,generated --under app,lib --source "$out/checked" --top 100000 --json > "$run/gap.json"
(cd "$run/app" && bundle exec ruby "$checkout/verification/metrics/declared_in.rb" "$run/gap.json" collection)
```

scarp exits with 1 when it reports an error; the document is written all the same.
`call_gap.rb` pairs the calls of the two documents by place, method name, and how the call is built, in the files both sides read under the named folders.
For each side it counts the calls that only that side checks (the other has an untyped receiver there), the calls whose result only that side knows, and the errors only that side reports.
It follows each lost receiver back to the first call, constant, parameter, or block parameter where the type went, so one missing declaration that 50 calls hang on is one row with 50 calls.
`--source` names the folder whose Ruby text it reads to follow a local variable to its assignment.
`declared_in.rb` then says where the folder's signatures declare each row: in the collection (and which library of it), in RBS's own core or standard library, in a signature a gem ships, or in the folder's own `sig/`.
That split matters, because the two sides differ in more than the collection: the released gem also writes signatures from the booted app, and RBS finds the standard library with no collection.

On 2026-12-14, with Ruby 3.4.10, scarp 0.1.0, and rbs 4.2.0, in the files under `app` and `lib`:

| Target | Files | Calls | Typed with the collection | Typed with none | Result known with the collection | Result known with none |
| --- | --- | --- | --- | --- | --- | --- |
| CodeTriage `b1041cb` | 70 | 2,116 | 1,268 (59.9%) | 1,199 (56.7%) | 810 | 669 |
| Writebook `45422f2` | 117 | 3,322 | 2,353 (70.8%) | 2,045 (61.6%) | 1,424 | 986 |
| Lobsters `264d589` | 139 | 9,894 | 6,524 (65.9%) | 5,526 (55.9%) | 4,670 | 2,980 |

The calls only the side with the collection checks, by where that side declares the type the other lost:

| Target | Calls | The collection | The gem's own signatures of the app | RBS core, standard library, or a gem's own | No declaration |
| --- | --- | --- | --- | --- | --- |
| CodeTriage | 100 | 38 | 45 | 14 | 3 |
| Writebook | 290 | 107 | 97 | 74 | 12 |
| Lobsters | 1,251 | 589 | 508 | 59 | 95 |

A row that two places declare counts under the collection.
These tables are of the stage `with_application`. With the stage after it, `with_standard_libraries`, the typed calls with no collection are 1,204 (56.9%), 2,123 (63.9%), and 5,585 (56.5%), and the standard library rows are gone: 95, 215, and 1,194 calls are left that only the collection's side checks.
The side with no collection checks 11, 59, and 214 calls that the other does not, and knows the result of 88, 107, and 413 more, mostly `params[]`, `redirect_to`, and the block of `respond_to`.
Each side reports errors the other does not: 48 and 26 on CodeTriage, 44 and 118 on Writebook, 259 and 199 on Lobsters, the collection's side first. Most are `NoMethod`: on the collection's side for a method a gem or the app adds to a Rails class, on the other side for a core extension it does not declare yet.
The released gem's side is plain scarp on the app, as `types.sh` measures it, without the comments `sigfactory check` adds for blocks that run on a class.
On Lobsters `types.sh` leaves out the signatures that oauth and oauth-tty ship, which name a type nothing declares; with either one the checker reads no file.
[The plan](../PLAN.md#the-rbs-collection) says what follows from the numbers.

## A neighbour release

To count how many types stay after a library release, with no change to sigfactory and no reading, a target needs a second lock that moves one gem family to another version.
`neighbour_lock.rb` makes it from the pinned checkout, which it does not change:

```sh
BUNDLE_PATH=/tmp/oss/bundle ruby verification/metrics/neighbour_lock.rb /tmp/oss/codetriage-static rails 8.1.4 /tmp/neighbour
```

It copies the target to `OUT/app`, pins the family's first gem to the version, and runs `bundle lock --update` on the family's gems only, with `--conservative`, so another gem moves only when Bundler must move it.
It writes each gem that moved to `OUT/moved.json`, builds the archive cache of the new lock in `OUT/cache` with `cache_shop.rb`, and bundles the copy so that a conformance can load its gems.
It prints each move, and warns for a gem outside the family with how it changed: `version moved`, `platforms only`, `added`, or `removed`.
Do not commit what it writes.

Then `method_review.rb diff OUT/app/Gemfile.lock OUT/cache <pinned cache>` lists the reviewed methods whose body the release changed.
On 2026-12-14, CodeTriage `b1041cb` with Rails 8.1.4.1 moved down to 8.1.4 (RubyGems has no later 8.1 patch): the 13 Rails gems moved, nokogiri lost its generic `ruby` variant (`platforms only`), and mini_portile2, which only that variant needed, went away. Two runs wrote the same lock, cache, and `moved.json` in about 30 seconds each.
Two reviewed methods changed: `ActionDispatch::Cookies::CookieJar#[]=` and `ActionDispatch::Cookies::SerializedCookieJars#parse`.

To check the target on the new lock, run `pipeline/run.sh` on `OUT/app` and `OUT/cache`, with `SIGFACTORY_TARGET_GEMFILE=OUT/app/Gemfile`.
The conformances that boot the shop load the shop's own Rails, so move the shop too and name its bundle: `neighbour_lock.rb test/fixture/shop rails VERSION SHOP_OUT`, then `SIGFACTORY_CONFORMANCE_GEMFILE=SHOP_OUT/app/Gemfile`. With both named, the route conformance still boots the target's copy.
The cable conformance installs the locked Action Cable from `OUT/cache` when the Ruby that runs it does not have that version.
Then `measure.rb --bump PINNED_OUT,MOVED_OUT` adds the `bump` field to the line.
On 2026-12-14, at `531c021` with the route change, CodeTriage on Rails 8.1.4 gave the same 94 errors and 1,335 untyped calls as on 8.1.4.1: every call stayed typed. The two changed cookie methods stood on the cookie conformance alone (2 questions, 2 observed), with no stop.

## Closures compared without a run

A conformance's closure (`run_evidence.rb`) names each method of a gem or of Ruby's own library that ran, with its body digest.
`dependencies/closure_sources.rb LOCKFILE CACHE CLOSURE [--git DIR]` reads each of those methods from the archive of the gem's locked version, or from Ruby's own library, and says whether the body is the same; it loads no gem.
These numbers decide whether a machine that holds only a lock and its archives can compare bodies in place of running the conformances.
They come from `pipeline/run.sh` at `1d74aae` on 2026-12-14, Ruby 3.4.10: 26 conformances on each target (25 on the shop).

Closure size, in methods:

| target | smallest | median | largest | all closures | in the target's lock | Ruby's own library | other |
|---|---|---|---|---|---|---|---|
| CodeTriage | 48 (nokogiri) | 1,265 | 3,862 (route_helper) | 36,536 | 88% | 9% | 3% |
| Lobsters | 7 (devise) | 1,248 | 3,350 (route_helper) | 33,195 | 88% | 10% | 3% |
| Writebook | 8 (devise) | 1,269 | 3,822 (model_query) | 30,665 | 92% | 8% | 1% |
| shop | 7 (capybara) | 969 | 3,226 (model_query) | 27,966 | 87% | 10% | 3% |

A conformance that skips (Devise or PostgreSQL absent) leaves a closure of a few methods. "Other" is Bundler, sigfactory (a path gem), and default gems that the lock does not name.

On a neighbour lock (Rails 8.1.4.1 moved to 8.1.4, as in "A neighbour release", on CodeTriage and on Lobsters, the shop moved too):

| | CodeTriage | Lobsters |
|---|---|---|
| closures the same line for line | 12 of 25 | 10 of 25 |
| closures that differ | 13, by 2 to 12 lines | 15, by 1 to 12 lines |
| did not run on the new lock | global_id (the locked railties is not installed as a gem) | global_id |

The lines that differ are 11 methods, the same on both targets: in actionpack, `CookieStore#initialize`, `Session::Compatibility#initialize`, `CookieJar#initialize`, `CookieJar#[]=`, `SerializedCookieJars#parse`, `MimeNegotiation#should_apply_vary_header?` and `#vary_headers`, `Rendering#_set_vary_header`, and `Parameters#each_key`; in activesupport, `Inflector#safe_constantize`; and Ruby's `Set#delete`, reached on one side only. Lobsters also differs by one Bundler line in two conformances.

Across targets, a conformance that runs in the shop's bundle has the same closure on CodeTriage and on Lobsters (14 of 26 have 0 lines of difference), so a record made on one app serves the other. On Writebook, which runs on Rails 8.2, every closure differs from the other targets', by 1 to 3,058 lines. Two runs of the same commit differ by a few lines too: `route_helper` gained 5 `mime-types` methods on CodeTriage, and `controller_response` lost `Mime::Type#eql?` on Lobsters, from the order of a hash.

Read back from the lock, with no run:

| target | time | same | differs | cannot read |
|---|---|---|---|---|
| CodeTriage | 25 s | 36,450 | 20 | 66 |
| Lobsters | 28 s | 32,961 | 168 (155 with Prism 2.1) | 66 |
| Writebook | 16 s | 30,405 | 53 | 207 |
| shop | 14 s | 27,903 | 0 | 63 |

- Every line that differs, and every line that cannot be read but sigfactory's own, is in the three conformances that run a child process (`assertion_calls`, `cable_assertions`, `global_id`). Their evidence names only the lock of the parent, sigfactory's own, while the child runs on the app's gems, so the lock to read `json`, `prism`, and Bundler from is not known.
- With token digests, the digest depended on the Prism that made it. On Lobsters, whose lock holds Prism 2.1, the conformances in the target's bundle digested with 2.1 and those in the shop's bundle with 1.9; outside the three child conformances, 50 lines differ when read with 1.9 alone and 37 with 2.1 alone, and 0 when each line is read with the Prism of its run. The tree digest (form `tree-1`) gives one digest under both Prism versions for all but 2 of the 21,237 defs of the locked gems (two ERB templates of devise that do not parse, which get no digest under 2.1), so a record names its form, not its Prism.
- What cannot be read: sigfactory itself, a path gem (63 lines; 183 on Writebook, whose bundle loads it in every conformance), and on Writebook the Bundler of the run (4.0.18), which is not the one the lock was bundled with (2.5.18).
- A closure holds only methods with a Ruby def in a file: a method written in C, made by `define_method` (it counts for the def around the block), or made by a string eval is never a line, and a second def of a name is its own key (`@1`). So none of those reasons occurs.

## A smaller unit than the closure

A closure is every method a conformance ran, setup included, so most of a closure is not what the conformance observes.
Two smaller units were measured against the neighbour lock of CodeTriage (Rails 8.1.4.1 and 8.1.4), on `pipeline/run.sh` runs of 2026-12-14 with tree digests. Neither changes which contracts apply.

- By phase (A): a conformance marks the calls it observes with `RunEvidence.observing { ... }`, and `run_evidence.rb` writes each method of the closure with its phase (`setup`, `observed`, or `both`) to `<conformance>.phases`. The unit is the methods that ran while observing. Three conformances are marked: `cookie`, `parameters`, `redirect`.
- By reach (B): from the calls in the conformance's own files, the methods of the closure whose names are reached through the bodies of the closure, by name. A body that calls `send`, `public_send`, `__send__`, `method_missing`, `instance_eval`, `instance_exec`, `class_eval`, `module_eval`, `define_method`, or `run_callbacks` stops the walk there.

The three marked closures:

| conformance | closure | setup only / observed only / both | A | B | A and B | lines that differ: closure / A / B |
|---|---|---|---|---|---|---|
| cookie | 1,248 | 806 / 281 / 161 | 442 | 848 | 347 | 11 / 7 / 11 |
| parameters | 1,511 | 921 / 432 / 158 | 590 | 1,060 | 492 | 12 / 9 / 12 |
| redirect | 1,543 | 774 / 540 / 229 | 769 | 1,109 | 596 | 4 / 0 / 4 |

Over the 25 closures that run on both locks:

| | closure | A | B | A and B |
|---|---|---|---|---|
| the same line for line | 12 of 25 | 13 of 25 | 12 of 25 | 13 of 25 |
| median size | 1,248 | 590 (the 3 marked) | 832 | 492 (the 3 marked) |

- Of the 11 methods that differ between the two locks, A keeps in its unit the ones the observed calls read: `CookieJar#initialize`, `CookieJar#[]=`, `SerializedCookieJars#parse`, `Set#delete` (cookie), and `Parameters#each_key`, the three vary-header methods, and `Inflector#safe_constantize` (parameters). It drops `CookieStore#initialize` and `Session::Compatibility#initialize`, which run when the app boots. So `redirect` is the same under A, and the other two still differ for the methods they observe.
- One line differs under A and not in the closure: `NilClass#blank?` ran while observing on one lock and only in setup on the other. A phase depends on the order of the calls, not only on the code.
- B drops none of the 11: their names are common (`initialize` through `new`, `[]=`, `parse`, `each_key`), so a walk by name reaches them. B shrinks the unit by a third and leaves the same closures equal.
- What a smaller unit misses by design: a value that setup made and the observed call reads. On CodeTriage, `ActiveSupport::CachingKeyGenerator#initialize` runs in setup only, and the signed cookie the conformance observes reads the key that generator caches (`generate_key` runs in both phases). A change in setup that the observed call reads through such a value is outside A.
- And a method reached only through a dynamic call: `ActionDispatch::Integration::Runner#method_missing` is in the `redirect` closure, and no walk by name reaches it.
- Methods that hold `__LINE__` (their digest moves when lines are added above them, see `dependencies/README.md`): 47 of the 7,896 methods in the union of the CodeTriage closures, 37 of 7,231 on Lobsters, and 34 of 6,929 on Writebook (by name; 7 to 9% of the methods could not be read from an installed gem).

## Why library bodies fall outside the shape rules

Measured on 2026-12-14 on the four locks of the shop, CodeTriage, Lobsters, and Writebook (tree digests): the contracts reach 327 bodies of 278 library methods, one body more than `docs/goals.md` counts.
Read with Prism, as in `docs/goals.md`: 23 are readers or forward one call, 83 are small (5 calls or fewer, no block, no `super`), 120 medium, 55 large, and 46 use metaprogramming.

The first thing in each of the 304 other bodies that the shape rules refuse, in source order:

| first reason | all 304 | the 83 small | after the parameters: all | small |
|---|---|---|---|---|
| an optional or keyword parameter | 139 | 37 | - | - |
| a call that is not one forwarded call | 68 | 24 | 132 | 49 |
| a condition that is not an argument or an instance variable | 57 | 11 | 110 | 20 |
| a short-circuit operator (`&&`, `\|\|`, `\|\|=`, `&.`) | 17 | 10 | 23 | 12 |
| `super` | 11 | 0 | 13 | 0 |
| a block | 9 | 0 | 21 | 1 |
| metaprogramming | 2 | 0 | 4 | 0 |
| `rescue` or `ensure` | 1 | 1 | 1 | 1 |

The last two columns skip the parameters and give the first reason in the body.

The 233 calls in the 83 small bodies, by the kind of the callee:

| callee | calls |
|---|---|
| unknown (a call on self to a method in another file, or a method of an unknown receiver that core does not have) | 110 |
| a core method, by name only (the receiver's class is not known) | 53 |
| a method of the same file that the contracts do not reach | 43 |
| a method of the same closure (one of the 327) | 14 |
| `new` on a named class | 7 |
| a method a contract types (a typed return in the RBS of the four runs) | 5 |
| a core method on a literal receiver | 1 |

Only 5 of the 83 small bodies call typed callees alone; 69 have 2 or more calls that are not typed.

What three wider rules would take, alone and together, over today's 23:

| rule | bodies added | small | with enough for what the contract takes | the bodies |
|---|---|---|---|---|
| a. a condition may be any call with no argument and no block; a leaf may be `self` or a required parameter never assigned again | 1 | 1 | 1 | `Object#presence` (`self if present?` gives `self?`) |
| b. a typed call is a typed expression inside today's shapes | 0 | 0 | 0 | |
| a and b | 1 | 1 | 1 | `Object#presence` |
| c. one expression language (literals, variables, branches, arrays, hashes, `\|\|=`, calls typed from the environment) | 3 | 3 | 3 | `ChainedCookieJars#permanent`, `#signed`, `#encrypted` (`@permanent \|\|= PermanentCookieJar.new(self)`) |
| all | 4 | 4 | 4 | the four above |

None of the four has a claim in `premises.lock.json`. What the contract takes is read from its markers: the parameter contract reads `presence` as self or nil, and the cookie contract holds that the three jars return their named classes. A type from the rule is that.

Upper bounds, with callees that are not known today counted as typed:

| also typed | b | a and b | c |
|---|---|---|---|
| core methods by name | 1 | 2 | 7 |
| and methods of the same file | 8 | 9 | 24 |
| and every call | 22 | 28 | 82 |

So the rules are not what stops the small bodies: the callees are. A small body calls 2 or 3 methods, and most of them are methods of Rails that no contract reaches or types. Wider rules pay only with an environment that types those callees.

Where the type could be wrong:

- a: `present? && self` returns `false`, not `nil`, so `&&` and `||` are not branches with a nil leaf; the rule takes only `if`, `unless`, and the ternary. The condition can be anything, because the result is a leaf whichever way it goes (`result_is_leaf`), but a condition that raises makes the method raise, and the type says nothing of that.
- b: another definition placed in front of the callee (a prepend, a reopened class, a refinement) changes its return; `run_evidence.rb` says when the contracts read a displaced method, and only for methods on the list. A callee that returns by raising gives no value, so the type of the call is only for the calls that return.
- c: `new` may be redefined on the class; `@x ||= expr` has the type of `expr` only while no other line writes `@x` (in the three jars, the line is the only write in its file); a local assigned again inside a branch has the union of its values, so the language must read each write in order and join them after the branch.

## Where the types of the app's own calls are lost

Static only, on the calls documents (`scarp check --calls`) of the second lap on the app's own methods (2026-12-14, before the later contracts), with the checked sources beside them.
No test is run, and no test is a source of a type; test calls are counted as calls that lose a type.
Each untyped call is followed back from where its receiver lost the type: through the exits of an own method, the arguments at every call of an own method's parameter (positional, optional, or keyword, matched by method name), and every write of an instance variable in the class.
A chain ends at a library method (or a method Rails generates on an app class: a fixture accessor, an association, a finder), at a typed value, or where the source does not say.
A call that reaches several library methods counts for each.

| | CodeTriage | Writebook | Lobsters |
|---|---|---|---|
| untyped calls | 1,330 | 2,726 | 3,989 |
| reach a library method | 610 | 1,702 | 1,823 |
| reach only library methods | 557 | 1,645 | 1,374 |
| every path ends at a typed value | 287 | 298 | 170 |
| library methods at a start | 84 | 106 | 187 |
| the top 10 hold | 297 (22%) | 1,092 (40%) | 833 (21%) |
| the top 10, app and lib calls only | 183 of 837 (22%) | 207 of 1,045 (20%) | 833 of 3,988 (21%) |

The top 10 starts, by calls downstream:

| CodeTriage | | Writebook | | Lobsters | |
|---|---|---|---|---|---|
| `Issue::_Rows#new` | 66 | `ActionDispatch::IntegrationTest#response` | 565 | `ActiveRecord::Base.preload` | 260 |
| `ActionController::Base#current_user` | 55 | `ActiveSupport::TestCase#users` (fixtures) | 142 | `User::_Query#first` | 227 |
| `ActiveRecord::Base.find` | 38 | `ActiveSupport::TestCase#oauth_clients` (fixtures) | 98 | `User::_ActiveScope#to_a` | 204 |
| `ActiveRecord::Base.first` | 32 | `ActiveSupport::TestCase#oauth_refresh_tokens` (fixtures) | 62 | `Set.new` | 204 |
| `Repo::_Query#find_by_full_name` | 31 | `Book::Accessable::ClassMethods#accessable_or_published_books` | 45 | `ActiveRecord::Base.find` | 201 |
| `ActiveRecord::Base.create` | 28 | `Book#accesses` (association) | 39 | `User.find_by` | 189 |
| `GitHubBub.get` | 25 | `Leaf#leafable` (association) | 39 | `ActionController::Base#flash` | 135 |
| `GitHubBub::Response.new` | 23 | `Leaf#edits` (association) | 38 | `ActiveRecord::Base#errors` | 72 |
| `Class#any_instance` | 21 | `JSON#parse` | 35 | `ActionController::Base#session` | 58 |
| `ActionMailer::Base.deliveries` | 21 | `Book#cover` (association) | 33 | `ActiveRecord::Base.connection` | 44 |

No single start holds much: the top 10 reach a fifth of the calls, except where one test helper (`response` in Writebook's integration tests) feeds 565.

Three rules for the app's own code, counted on app and lib only:

| rule | CodeTriage | Writebook | Lobsters |
|---|---|---|---|
| own methods | 318 | 542 | 778 |
| every exit is a literal, `self`, `nil`, or a call the gem types (no `yield`; `rescue` and the implicit `nil` count as exits) | 84 | 142 | 208 |
| calls that lose the type at an own method's return | 357 | 931 | 544 |
| of those, on a method whose every exit is typed | 20 | 19 | 26 |
| methods that return a parameter as it is, or in a literal array or hash, with no call on it and no write to it | 2 | 0 | 0 |
| instance variables written in app and lib | 118 | 57 | 226 |
| every write typed, over the class, its superclasses, its concerns, and its subclasses | 33 | 10 | 80 |
| every write typed, in the first file that writes it | 34 | 10 | 80 |
| typed in one file and not in the whole | 1 | 0 | 0 |

- The rule on exits is small: most own methods that lose a type return another own method's value, an instance variable, or a library call that is not typed, so a rule on exits pays after the library starts above are typed.
- The rule `[T] (T) -> T` finds 2 methods in three apps.
- The one instance variable the one-file view gets wrong is `User @issue_assigner`, which a test sets with `instance_variable_set`.

Where the type could be wrong:

- Exits: an exit the walk misses (a `throw`, a `next` in a block that is the method's body, `break` out of a loop, `exit`), or a method redefined by a later reopening of the class or by a concern.
- A parameter: a caller this walk does not see (a `send`, a callback, a caller in a gem or a view), and a method that changes the parameter in place (`<<`, `merge!`) so the value it returns is not the one passed; the count takes no method that calls anything on the parameter.
- An instance variable: a write from a test (`instance_variable_set` in CodeTriage's `user_test.rb`), from a subclass in a file the class does not name, through `instance_variable_set` with a computed name (Writebook's `SetBookLeaf`), or before the class body runs.
- And every count matches methods by name, so a name defined twice in different classes reads both.

## Count what stands on other Rails releases

Use a fresh local gem repository. Put trusted archives in its `gems/` folder.
Start with the shop lock. Pass the releases, in order, and a clean Rails checkout for main.
The archive command checks released gems against RubyGems and builds the checkout locally.
It also takes `name=version` for a dependency that another release needs outside the shop lock.
Rebuild the index with that command whenever the cache changes.

```sh
repo=$(mktemp -d)
ruby verification/dependencies/cache_shop.rb "$repo/gems"
ruby verification/metrics/rails_archives.rb "$repo" "$@" "$rails_checkout"
main=$(cat "$rails_checkout/RAILS_VERSION")
bundle exec ruby verification/metrics/rails_releases.rb "$repo" "$repo/results" "$@" "$main"
```

Here the shell arguments are published versions, oldest first.
Include the archives named in the reviewed list for the line counts.
The report counts added and removed lines against the first available reviewed body.
A missing reference archive gives a null line count.
Keep the checkout commit with the report because different builds can have the same version.

Each release gets a temporary copy of the shop with its own lock.
The local repository must hold a solution for every release.
The command writes the lock, the review diff, the observer logs and a JSON report under the new output folder.
It counts reviewed Rails methods by key, including methods whose marker has gone away.
The folder count includes all shop contracts and requires every part of a contract.
The shipped count checks the source premises alone. Runtime lookup can still withhold a type.
A boot error leaves the second folder count null. An unresolved observation cannot support a body.
The new body count compares each key with the previous release, including keys absent there.

## Which parameters could take their type from their callers

A parameter's type is a claim about every caller, so the gem may write one only where every call is seen.
`parameter_callers.rb` counts, before that rule is built, how many parameters it would reach and what a type there would unlock:

```sh
ruby verification/metrics/parameter_callers.rb <app> <output folder> [--renamable <renamable output>]
```

The app is a copy where `sigfactory init` and `sigfactory rbs` ran (`targets/gem_app.sh` makes one), with the test folder in its Steepfile's `check` line, because a call in a test is a call.
The script runs scarp there once with `--calls` and keeps the document in the output folder.
It puts each method with a parameter in the first group that fits: called by Rails with values the app passes elsewhere (a job's `perform`, a mailer action, `initialize` from `new`, a helper only a template calls), called by Rails or a gem with values the app does not pass (an action, a callback, an override of a library's method), never called by name, private, or public.
For each group it says which methods have every call seen and, of their parameters, how many get a typed value from every call (with the size of the union), how many get an untyped one (with where that value lost its type), and how many have no call.
For the others it lists each reason a caller may be unseen: a call of the name on an untyped receiver, a non-literal `send` that could reach the class, the name as a symbol handed to a call, a template or a file outside the checked folders that names it.
A non-literal `send` on an untyped receiver opens every public method at once, so the methods it alone opens get a row of their own.
`summary.md` holds the tables and `summary.json` five examples of each group.

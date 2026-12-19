# Dependencies

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Measuring the shop dependencies

Run from the repository root with Ruby, Bundler, Prism, RBS, Minitest and curl.
Use a separate cache for each platform. Only the first command needs a network.
The archives stay outside the repository.

```sh
cache=$(mktemp -d)
ruby verification/dependencies/cache_shop.rb "$cache"
ruby verification/dependencies/inventory_test.rb
```

The report lists every locked gem name once, its platform variants, direct
dependency status, selected archive and SHA-256. The scanner reads Ruby
files under lib/ from verified archives. It retains missing archives,
ambiguous selections, parse failures, native file paths and gems with zero
candidates. For the inventory alone run
`ruby verification/dependencies/inventory.rb test/fixture/shop/Gemfile.lock "$cache"`.
This experiment assumes a RubyGems lockfile with checksums.

The unit of measurement is a public method candidate reported by Outline
in one file. Reopenings can duplicate a method across files. Dynamic
definitions, native entry points, inherited methods, other load paths
and changes to visibility across files require a runtime comparison.
Parameter slots include rest and block parameters. Unknown value types
stay in the counts. No placeholder signatures are generated.

### First measurement

With Ruby 3.4.8 on x86_64 Linux, Bundler 2.6.9, Prism 1.5.2 and RBS 3.8.0,
the shop has 2 direct and 64 transitive dependencies. All 66 archives
matched. There were no parse failures. Thirteen gems contained potential
native sources or binaries. Three had no public candidates under lib/
(action_text-trix, io-console and rails).

| Measure | Count |
| --- | ---: |
| Public candidates | 27,264 |
| Conditional return types | 1 |
| Unresolved return types | 27,263 |
| Parameter slots with inferred value types | 0 of 24,159 |

The first version of [Readers](../returns/readers.rb) handled zero-argument singleton methods in a
top-level module with a single literal or a read of a directly assigned
literal constant. It records the file, source lines and assumptions beside
each generated RBS fragment. The shop conformance executes only the reviewed,
digest-pinned Rack version file. It parses the generated signature and
checks the observed call with RBS::Test. The real string passes, changing
the declaration to Integer fails, and an extra argument fails in both
Ruby and the checker. This is a method-level conformance. The app has not been
type checked with the generated fragments alone.

## One reader environment

The earlier shop chain built this environment on the shop. That chain is
gone. The assembly still has its test:

```sh
bundle exec ruby verification/dependencies/environment_test.rb
```

The chain wrote source.json and runtime.json, then builds sig/readers.rbs
and sig/evidence.json. The snapshot records the source report digest.
Evidence includes both input digests, the signature digest, counts for
every gem, source lines, assumptions, widening decisions and exclusions.
The inventory retains candidates without type evidence.

[Assembly](environment.rb) follows actual namespace and superclass paths,
stopping at Ruby core declarations. It avoids autoloads and checks the
constant still refers to the sampled module or class. The runtime audit
compares dispatch on named classes and modules, including mixins. Private
namespace components, missing parents, unavailable generic arguments and
unexplained overrides prevent emission. Each candidate has one primary
reason. For instance, an unknown override in a subclass can prevent a
literal return type from being inherited even when the ancestor body is
known.

| First assembly of 846 zero-argument readers | Count |
| --- | ---: |
| Emitted, including 34 widened boolean results | 518 |
| No unique active definition and matching source | 285 |
| Incompatible or unknown dispatch | 22 |
| Private constant on a required path | 18 |
| Missing type arguments for Hash | 2 |
| Unnamed or unbound superclass | 1 |

On the shop, two fresh boots produced byte-identical RBS with 332 class
and module declarations and 518 methods from 16 gems. Prism accounts
for 303 methods. The file contains no untyped placeholders. RBS validation
passed. [Steep callers](../returns/callers.rb) loads all declarations together with
collection loading disabled. Each reader has a caller returning its
declared type, a call with one extra argument, and a caller claiming an
array of strings. The last claim conflicts with every zero-argument reader.
Two Rack errors bring the expected total to 1,038 diagnostics. The check
compares the complete list of file, line and diagnostic identifiers.

## Checking dependencies without an application boot

The isolated dependency check loads selected entry points from the
verifier's bundle. The selected gems and their runtime dependencies
must have the versions recorded in the archive inventory. Conformances resolve each active method to its installed file
and compare the digest with the archived source. The output records
the entry points, dependency versions and parent inventory digest.

For example, the parser version in an inventory can be exercised
using these entry points when they exist in the verifier's bundle.

```sh
bash verification/dependencies/isolated_dependency_check.sh "$inventory" tmp/parser-grammars parser \
  parser/ruby{18,19,20,21,22,23,24,25,26,27,30,31,32,33,34}
```

A JSON plan can select several gems. They load in the listed order,
and the observer attributes the active definitions after all entry
points have loaded.

An empty entry list selects a package for activation without requiring
a file from it. This supports metagems such as Rails. The plan must
still include at least one file in another entry list.

```json
{
  "ast": ["ast"],
  "racc": ["racc"],
  "parser": ["parser/ruby34"]
}
```

```sh
bash verification/dependencies/isolated_dependency_check.sh "$inventory" tmp/parser-dependencies --plan plan.json
```

The denominator includes all public source candidates in the selected
gems. The check exercises the checkable shapes recorded by the
inventory, including literal results, receiver and argument identity,
local bindings, array indexing, branches, tuples and records.
A return that depends on reading a live constant stays unresolved
in this check. It validates the
resulting RBS, checks callers in Steep and builds the corresponding
Lean certificates. A method whose entry point or override is missing
from the observations remains unresolved.

The isolated run writes `coverage.json` for the entire locked inventory,
including packages outside the conformance plan. It records archive availability,
activation, dependency status, source candidates, conformance outcomes and rejected
reasons. Its parameter counts distinguish constrained types, a shape with an
unconstrained component, `top`, and `untyped` in the emitted RBS. Native source
files are counted separately from Ruby method candidates. A Lean certificate
checks that the per-package counts account for every scanned candidate and
sum to the report.
Constructor and reader contracts also have per-package counts. Their
source unit is a class pattern. The report tracks accepted and unresolved
classes and totals the emitted constructor and reader entries with the
ordinary method declarations. Lean checks the two totals against their
respective source units.

The run also writes `entrypoint-suggestions.json`. It groups unmatched
methods by their archived Ruby file and ranks files by the number of
candidate definitions. Files already observed through Ruby's loaded
features or through the method snapshot are excluded, as are methods
already observed under the same owner and name. A suggested entry is a
file to try in another isolated conformance. It can still require a different
boot order or additional dependencies.
Unresolved constructor patterns whose class was absent from the runtime
snapshot can also suggest an entry. Their archive file must be absent
from the loaded-file observations and the digest must match preflight.
One entry can carry both method and class candidates.

With an archive cache, `entrypoint-preflight.json` compares direct literal
loads in the suggested source with the verified archives, activated versions
and local Ruby standard library. It records absent providers, incompatible
platforms, version mismatches and unresolved load expressions. A candidate
with no known blocker can still fail on conditional or indirect loads.
For direct dependencies absent from the conformance activation set, the same
report lists conventional Ruby entry candidates from verified archives.
It prefers the exact gem name, falls back to a unique underscore or
slash variant, and records missing, ambiguous and platform-incompatible
cases. Literal requirements are measured against the current activation
set. Adding a root can activate dependencies that were initially absent.

### Checking a locked archive closure

Pass an archive cache before the plan to prepare the selected
dependency closure from the inventory.

```sh
bash verification/dependencies/isolated_dependency_check.sh "$inventory" tmp/archive-checked \
  --archive "$cache" --plan plan.json
```

The preparer verifies each archive digest, validates dependency
requirements against the locked versions and orders activation from
dependencies to dependents. It reuses installed matching packages
when available and installs missing packages from the cache into a
temporary gem home. Native extensions can require the Ruby headers
and a compiler. The runtime must match the selected archive
platform. Use the locked archive for that platform when building
the inventory.
If the cache contains several locked variants, the inventory selects a
unique host-compatible candidate and verifies its locked checksum. Cases
with several compatible candidates require a cache with an explicit
variant choice.

When `BUNDLED WITH` names a version with an archive checksum, the
inventory records that Bundler package as toolchain metadata. Bundler
can then satisfy a gem's runtime dependency through the same archive
verification path. The report keeps the toolchain package visible
alongside direct and transitive dependencies.

A fresh Ruby process activates the pinned packages before loading
the conformance code. The report includes the activation source and
archive digest for each pinned dependency and the versions of the
conformance tools. The RBS assembler, caller checks and certificates run
in the verifier's bundle.

The isolated observer also considers pinned transitive gems that load
a Ruby file while the explicit entries run. It records those new
files and distinguishes them from the verifier's already-loaded
files and from activation alone. The usual source and dispatch checks
apply to every inferred declaration from those gems.

For the packaged SQLite extension, a small set of native methods has
contracts backed by exact C registration and return bodies. Conformance
checks the loaded Ruby ABI binary against the archive digest, verifies
native ownership and arity, and runs the methods against an in-memory
database. Lean checks the recorded integer and boolean results against
the emitted RBS. The correspondence between the archived C source and
its binary relies on the gem release.

`SQLite3::Statement#step` is checked against the complete archived C
body for the row-and-exhaustion contract. A row can contain integers,
floats, text or blob strings, and `nil` for SQL NULL. Exhaustion returns
`nil` for the whole row. The conformance also checks a 64-bit row ID, the
change count, and statement column and parameter counts.

The binding contract covers integer indexes and string or symbol
parameter names. It supports integers, floats, strings and `nil` as
values. The conformance checks round trips for those cases, rejection of an
unknown parameter and a boolean value, clearing bindings, and receiver
identity across binding, reset and clear. Parameter existence depends
on the prepared SQL. Additional implicit index coercions remain open.

The Ruby wrapper `Database#prepare` returns an open statement when
called without a block. With a block it yields the statement and
returns the block's result type. The conformance checks that the wrapper closes
the statement after a normal return and after an exception.

SQLite's result builders choose an array cursor or a hash cursor using
`results_as_hash`. The common `ResultSet#next` contract admits both
shapes. `HashResultSet#next` retains its narrower hash result. Both
include `nil` at exhaustion, and hash rows can contain `nil` values.
The conformance checks the alias, active Ruby methods and the matching native
statement before the cursor signatures enter the dependency bundle.

Prism's pinned C extension supplies parser entry points and Ruby result
types. The conformance checks both a successful parse and syntax recovery
that still returns a program node. The signatures cover string input,
file path and starting line. Lean records the distinction between a
returned tree and a successful parse, and checks the complementary
success and failure predicates.

Prism's packaged `config.yml` supplies the generated AST field shapes.
The conformance checks the pinned C bridge and Ruby sources, confirms every
getter against the active reflection table, and checks values from
successful and recovered parses. Child fields use the common
`Prism::Node` type, which also admits recovery nodes. Lean checks the
schema-to-RBS type mapping for each emitted getter. Steep checks typed
callers, including a caller that must handle a missing call receiver.

The isolated conformance also checks stored constructor arguments from the
selected gems against their active Ruby definitions. The runner emits
`sig/dependency_storage.rbs`, keeps accepted and rejected candidates in
`sig/dependency_storage.json`, and validates the generic readers with
Steep and Lean alongside the ordinary reader signatures.

### Installed gems kept between runs

The assertion call, cable assertion and global ID conformances run their
cases in a child Ruby over gems installed from the archive cache.
`installed_archives.rb` installs them. With
`SIGFACTORY_INSTALL_CACHE` set, it keeps each install in a folder under
that root, named by the SHA-256 of the archive files and by
`RUBY_DESCRIPTION`, so another archive or another Ruby gives another
folder. It installs into a temporary sibling and renames it into place
only when the install is complete, so a killed run or two runs at the
same time never leave a half folder. Without the variable it installs
into a temporary folder and removes it at the end.

`pipeline/run.sh` sets the variable to `.installed`
under the archive cache argument when that folder is writable and the
caller did not set it. Remove the folder to install again.

### Conformance results kept between runs

`conformance_cache.rb` keeps what a conformance printed and the evidence it left, and
gives them back while nothing the conformance stood on has changed.
`pipeline/run.sh` uses it only when the caller names a
folder in `SIGFACTORY_CONFORMANCE_CACHE`; with no variable every conformance runs.
A wrong hit would hide a real change, so a conformance that the key cannot
name is run every time, with the reason on stderr (`conformance cache: not
kept: ...`).

The key has a fixed part, the gems, and the files of the repository. The
fixed part is the SHA-256 of the conformance, of `conformance_server.rb`, and of the cache's own code
(`KEY_CODE`); of every file of an app whose `config/environment.rb` the
conformance requires through `require_relative`, found by a walk with Prism
(outside `tmp/` and `log/`);
`RUBY_DESCRIPTION`; each argument, a file by its content and anything else
as text; the Gemfile and lock of the bundle; and each variable the walked
files read, a file by its content. An entry also holds the gems the
conformance loaded, from its evidence, and it is a hit only while each of them
is the same now. `loaded_gems.rb` says what a gem is, by its name, version,
and platform: the archive digest in this run's inventory, else the
checksum in the lock the conformance runs on (the shop's own bundle, or the one
that `SIGFACTORY_CONFORMANCE_GEMFILE` names), the revision of a git gem in that
lock, or the Ruby of a default gem. When the inventory and that lock name
one gem with two digests, the gem is none of these. The evidence names the
SHA-256 of each lock a process ran on (`locks`). A gem that the conformance did
not load can change and still give a hit.

The files of the repository are the ones the conformance's processes met:
each file of `$LOADED_FEATURES` under the root when the process ends, so a
file that an autoload or a `require` inside a method loaded is there, and
each path it read, opened, or asked about, each folder it listed, and each
glob, through Ruby's File, FileTest, IO, and Dir methods
(`repository_inputs.rb`, the evidence's `repository`). An entry is a hit
only while each is the same now. A file the walk finds but the run never
loaded can change and still give a hit; the walk still decides what is
never kept and which variables are in the key. A run whose evidence holds
no such record is not kept.

A run is not kept when it failed, printed a premise stop on stderr, or
loaded a gem that none of these name, such as a path gem
(`loaded_outside`), and a conformance
is never kept when a walked file loads a file, requires a computed path or
one outside the repository, or reads a variable by a computed name, or
when a variable it reads names a folder. `writer_conformance`,
`postgres_timestamps_conformance`, and `library_surface_conformance` are run
every time, and so is a conformance that runs in the application of the run
(`on: :application`), which the pipeline never takes a kept result for.
A reused evidence file carries `reused_from` (the time and commit of the
kept run), and `evidence_check.rb` counts them.

Measured on 2026-12-14 with the shop smoke (`pipeline/lean_smoke.sh`): 162 s with
no variable, 164 s cold, 134 s warm, with 16 of the 21 conformances reused. The
evidence summary and every observation file were the same in the three
runs:

```sh
diff ec264.json ec265.json && diff ec264.json ec266.json   # evidence_check.rb --json without "reused"
cmp obs264.txt obs265.txt && cmp obs264.txt obs266.txt     # *_observations.json and portable.json
```

On the targets, one at a time at one commit, each with its own empty
cache folder, then again (wall time of `pipeline/run.sh`, conformances
reused of 22):

| Target | No variable | Cold | Warm |
| --- | --- | --- | --- |
| CodeTriage | 210 s | 220 s | 186 s, 15 |
| Lobsters | 243 s | 252 s | 224 s, 15 |
| Writebook | 303 s | 308 s | 313 s, 0 |

The errors (94, 309, 256), the untyped calls, the result lines, and the
evidence summary without `reused` were the same in each target's three
runs. `portable.json` differed only in how the checker prints type
variables and the order of a union, which two runs with no variable show
too. Writebook keeps nothing: the bundle it boots holds this repository
as a path gem, which no lock names. The reused conformances are the short
ones, so a warm run saves about a tenth.

A cache warm from CodeTriage reuses no conformance for Lobsters (219 s, then
251 s, 309 errors): the key holds the app's lock, and the two locks
differ. A cache is worth keeping per app, not across apps.

To keep one between runs on a machine, set
`SIGFACTORY_CONFORMANCE_CACHE` to a folder outside the output folder, one per
app.

## Anchoring a lock without checksums

Campfire's lock has no `CHECKSUMS` section, and the inventory refuses an archive it cannot check.
`anchor_lock.rb` writes a copy of such a lock with the SHA-256 that RubyGems publishes for each version and platform this machine resolves, and downloads each archive only when it matches.
It leaves the original lock unchanged, and writes `anchors.yml`, one package per line, with the anchor of each: `rubygems` with its digest, or `git` with its remote and revision.

```sh
bundle exec ruby verification/dependencies/anchor_lock.rb verification/targets/campfire/Gemfile.lock "$run/campfire" "$run/campfire-cache"
bundle exec ruby verification/dependencies/inventory.rb "$run/campfire/Gemfile.lock" "$run/campfire-cache" > "$run/campfire/inventory.json"
```

A gem from git has no published archive. The script checks out the locked revision, checks that the tree is clean at that commit, and builds the archive from its gemspec with a fixed `SOURCE_DATE_EPOCH`, so a second run gives the same bytes.

On Campfire at `8a58768` (x86_64-linux), 127 packages are anchored by RubyGems and 17 by git: the 13 Rails gems at `439aad5`, importmap-rails, propshaft, surfguard, and turbo-rails.
The inventory then reads all 144 packages, with `unavailable: 0` and 61957 public candidates.
A file under a generator's `lib/generators/*/templates/` is a template, not Ruby: it is often ERB.
The inventory lists such a file under `generator_templates` and does not count it as a parse error, so jbuilder's two templates no longer stop it.

This anchor is weaker than a lock's own checksums: it trusts what RubyGems serves now and what the git remote holds at the commit, not what the author resolved.

## Method bodies across Rails versions

`body_versions.rb` digests the public methods, in the twelve Rails gems, whose names CodeTriage calls.
A call is a Prism call node in `app`, `lib`, `test`, or `config`, the same count the daily metrics use.
The digest is the Prism tree of the def, so a comment or a change of whitespace does not change it.
Archives are kept only when their SHA-256 is the one RubyGems publishes.
The 8.2 alpha is git commit `439aad5ac9b0af1c24ef0aa0ff05b0d07c9da9a7`, checked out and confirmed at that revision.

```sh
ruby verification/dependencies/body_versions.rb /path/to/codetriage "$cache" verification/dependencies/body_versions.jsonl
```

On 2026-12-14, Ruby 3.4.10, x86_64 Linux, CodeTriage `b1041cb` (808 call names, 2132 methods present in at least one version).
The released versions are every final 8.0 and 8.1 from 8.0.0 through 8.1.4.1, betas and release candidates left out.
Across a patch, 99.21% to 100% of the methods present on both sides have the same body.
The lowest patch is 8.1.3.1 to 8.1.4, 1763 of 1777.
From 8.0.5.2 to 8.1.0, 1622 of 1720 (94.3%) stay the same.
From 8.1.4.1 to the alpha, 1468 of 1686 (87.1%) stay the same.

Of the marker and digest premises that hold on 8.1.4.1, none stop on any patch step.
`queries/portable_model_queries.rb` stops between 8.0.5.2 and 8.1.0.
On the alpha, that contract stops, and so do the effects contract (`contracts/shapes/effects`) and the routes contract (`contracts/gems/actionpack/routes`).
The lines are in `body_versions.jsonl`, and the pairs are in `body_versions_summary.json`.

## Reviewed method bodies

A marker premise asks that a line be in a locked file.
The line can stay while another line of its method changes: between Rails 8.1.3 and 8.1.4.1, 6 of the 184 methods that the markers sit in changed that way.
So `method_digests.rb` holds each marker to the method it sits in.
The digest of a method is the SHA-256 of the def's syntax tree, read through the frozen table of `lib/sigfactory/tree_digest_form.json` (form `tree-1`): node types and their fields, without locations, so comments, whitespace, and the place of the def do not count, except the line of `__LINE__` and the source encoding, and the path of `__FILE__` never counts.
The list's first entry, `form`, names the form its digests are in, with the Prism version it was written with as a note; a list of another form is refused whole, and so is run evidence of another form.
A def with syntax the table does not know gets no digest, and a contract that reads it stops with that reason.
The test of the form lists what the bundle's Prism reads that the table lacks; the answer is a new form, written with `ruby verification/dependencies/tree_digest.rb write` and carried to the list in one commit.
A contract stops when a marker sits in a method whose digest is not on the reviewed list, `metrics/premises.lock.json`, unless [a conformance stands in place of the reader](#a-conformance-in-place-of-a-reader).
A marker in a class body names no method and stays a bare marker.
The digest covers the method, not what it calls; the conformances on the app's locked gems are the check for callees.

A marker written as `"Owner#name: line"` is looked up in that method alone, with the whole nesting as the owner: `"ActiveSupport::Notifications::Instrumenter#instrument: yield payload if block_given?"`.
`@1` after the name picks the second def of that name in the file.
A plain marker is the first line of the file that is the text, which can be a line of another method.
That happened four times in the Rails gems the targets lock, so write each new marker in the scoped form.

The list has one method a line, so two agents that add methods change two lines. An entry holds:

- `markers`: the marker texts that sit in the method.
- `claim`: what the contracts take from the method, in one sentence.
- `reviewed`: each body digest that may stand, with the gem it was read in.
- `notes`: for a body accepted from a diff, why the claim holds for it. A body with no note came from a lock whose conformances pass.
- `refused`: each body that was read and does not keep the claim, with the reason. The contracts stop on it until a contract changes.

When a lock changes, list the methods to read. This needs the lock and its archive cache, not a run of the app, and takes 2 to 4 seconds for one target:

```sh
ruby verification/dependencies/method_review.rb diff "$app/Gemfile.lock" "$cache" [cache of the gems reviewed before ...]
```

Each method comes with its claim, the contracts that hold its markers, and its diff from a reviewed body.
Read the diff against the claim, the contract, and the contract's Lean model. Then record one decision for each method:

```sh
ruby verification/dependencies/method_review.rb accept "$app/Gemfile.lock" "$cache" KEY --note "Why the claim holds for this body." [--claim "What the contracts take from the method."]
ruby verification/dependencies/method_review.rb refuse "$app/Gemfile.lock" "$cache" KEY --note "What the body does that the contract does not allow."
```

`accept` needs a note, and a claim when the method has none. No command adds a changed body without them.
When the marker hit the wrong method, do not accept: write the marker in the scoped form.
The command also lists each marker whose file is in the lock's gems while its line is not. A contract that needs that line does not apply to the lock.
`--stops FILE` adds the stops of a run, which the run writes when `SIGFACTORY_PREMISE_STOPS=FILE` is set; a marker in a list with no path key is seen only that way, until a run has reached it once.

`baseline LOCKFILE CACHE` adds each reached method that is not on the list, for a lock whose conformances pass, and leaves every changed body for `diff`.
`claim KEY TEXT` writes the claim of a listed method.
`unclaimed LOCKFILE CACHE [CONTRACT...]` prints each method with no claim that a marker of the contracts sits in, with the contracts, the markers, and the body: what the writer of a claim reads.
`scoped LOCKFILE CACHE [CONTRACT...]` prints each marker that names no owner and sits in a def, with the `"Owner#name: line"` form to write in its place. The owner is the def that the lookup finds today, so check that it is the method the contract means before you write it; a `def` line of a name that the file defines twice is the usual case where it is not.
`check` fails when an entry is not sound as a record, and `check.sh` runs it.
`observed LOCKFILE CACHE EVIDENCE` prints, for each contract, how many of the methods its markers reach a conformance it names ran, from the run evidence of a pipeline on that lock, and each method that still needs a reader when it changes.

On 2026-12-14, Ruby 3.4.10: the list holds 288 methods. `diff` gives 0 methods to review for the shop, CodeTriage `b1041cb`, Lobsters `264d589` (all three on Rails 8.1.4.1), and Writebook `45422f2` (Rails `439aad5`, the 8.2 alpha).
Writebook's lock changed 53 of the methods; each was read against its contract and has a claim and a note.
Nine markers have no line in the alpha's files, in Action Cable's async and test adapters, the polymorphic routes, the route mapper, and the polymorphic `belongs_to`; their contracts do not apply to Writebook.

## What a conformance stood on

A reviewed body says what the archive holds, not what Ruby runs.
`run_evidence.rb`, loaded before a conformance in the bundle the conformance runs in, writes what the run stood on when the conformance ends:

```sh
out=$(mktemp -d)
shop="$PWD/test/fixture/shop"
lock="$shop/Gemfile.lock"
bundle exec ruby verification/dependencies/method_review.rb reached "$lock" "$cache" > "$out/reached"
rule="$PWD/verification/contracts/gems/actionpack/strong_parameters"
evidence="$PWD/verification/dependencies/run_evidence.rb"
lean --run "$rule/StrongParameters.lean" > "$out/cases"
(
  cd "$shop" || exit 1
  SIGFACTORY_RUN_EVIDENCE="$out/evidence" SIGFACTORY_REACHED="$out/reached" \
    bundle exec ruby -r "$evidence" "$rule/strong_parameters_conformance.rb" --cases "$out/cases"
)
```

Run this from the repository root with `cache` set to the absolute path of the verified shop archives. The `reached` command runs once for a lock, in sigfactory's own bundle. It prints each method that a marker sits in on that lock, with the digest of its body in the gem's archive, one a line.
The reviewed list holds the methods of every lock that was read. On one lock, a listed name can be made in another way: Rails 8.1 makes `ActionDispatch::Integration::Runner#get` with a string eval, and the alpha writes a def. No contract reads such a method on that lock, so the facts at the end of a conformance are about the reached methods alone.
Without `SIGFACTORY_REACHED` they are about every method on the list, and `definitions.judged` in the evidence is `listed` in place of `reached`. A pipeline requires `reached`.
A `SIGFACTORY_REACHED` that names no file stops the process before the conformance runs.

`<folder>/<conformance name>.json` holds the Ruby that ran, the active definitions, and a summary of the closure.
`<folder>/<conformance name>.closure` holds the closure: each method of a gem or of the standard library that ran, with its body digest, one a line, sorted.
Two runs of one conformance on two locks compare with `diff`; the same closure digest says that both ran the same Ruby code.
The file requires nothing until the conformance ends, and with no folder set it does nothing.

`active_definitions.rb` gives each method on the reviewed list, and each reached method, one state in the process:

- `active`: the owner answers the name with the listed def, and its body is on the list. For a reached method, the body is also the one in the gem's archive.
- `displaced`: a prepended module answers first, the name is defined again in another place, or the installed body of a reached method is not the archive's. A prepended module that answers first leaves the owner's def standing only where each def ahead of it is a reached method of the lock with the archive's body and a reviewed one, as Active Support's `LocalCache#increment` is ahead of `MemoryStore#increment`. The contracts that read the method do not hold in this process. The run prints `premise stopped: ... is not the active definition` for each.
- `unreached`: no marker sits in the method on this lock. It is never a stop.
- `unlisted`: the listed def answers with a body that is not on the list. For a reached method, `method_review.rb diff` shows the same body to review.
- `inactive`: the file defines the name more than once, and another of those defs answers. A reached method is `displaced` in this case, because its marker sits in a def that does not run.
- `absent`: the process did not load the owner. The check loads nothing to find out.
- `unsettled`: the key's nesting does not say which object owns the method, as for a def in a block.

The closure's `ran_unlisted` names each reached method that ran with a body that is not on the list or is not the archive's. A conformance stands when `displaced` and `ran_unlisted` are both empty.

On 2026-12-14, Ruby 3.4.10, the locks reach 235 methods for the shop, 269 for CodeTriage, 265 for Lobsters, and 262 for Writebook, and each of those bodies is on the list.
In the booted shop with every class loaded, 168 of the 235 are active, none is displaced, 66 are in gems the shop does not load (Capybara, Devise, Action Cable, and others), and 1 is unsettled. The other 53 methods on the list are unreached.
A shop boot with one `params.expect` call and one `Rack::Utils.status_code` call takes 0.9 s alone and 2.4 s with the evidence; its closure holds 983 methods, 21 of them reached, and `ran_unlisted` is empty.
A module prepended to `ActionController::Parameters` in that boot, with an `expect` that only calls `super`, gives one `displaced` method and the `premise stopped` line.

`pipeline/run.sh` runs this for every conformance of a target.
It writes `reached` once, runs each of its 22 conformances through one shell function that loads `run_evidence.rb` with both variables set, and then runs `evidence_check.rb "$output/evidence"`.
A conformance that boots the shop and does nothing before that boot but load the form and define its own modules (`Folder#boots` in `contracts/contracts.rb`, the words `boots-memory` and `boots-plain` of `contracts/list.rb`) runs in a child of `conformance_server.rb`.
The server is started as such a conformance is, with the same folder, bundle, environment, and `run_evidence.rb`, once per kind: the bundle of the step and `database: :memory` or none.
It boots the shop with the trace on, stops tracing, and forks a child for each conformance from that booted parent alone: the child takes the conformance's name, writes its own output after what the boot printed, and leaves its own evidence, which starts from the methods the boot ran and the files of the repository the boot met.
A gem may hook `Process._fork`, and the hook runs in each child and never in a process booted alone: the debug gem reactivates its session there, and its methods join the evidence.
Forking under the hooks with the `_fork` Ruby defines leaves such a gem in a state it does not expect, and a child of a target that loads the debug gem never ended.
So the server serves a boot only where each hook has nothing to undo in it: Active Support's, with only Rails' own callbacks (Active Record drops its pools, which hold no connection, and the evented file checker starts its listener again), and sqlite3's, which closes the writable databases a child inherits, of which there are none.
With any other hook, or with something to undo, each conformance of the kind boots alone, and the server says why on its boot's error output.
Then a child's evidence is the evidence of the same conformance booted alone: on the shop all 74 conformances left the same `.json` and `.closure` both ways, and `conformance_server_test.rb` holds it on an invented app.
The server leaves no evidence of its own, and a step whose server did not boot runs its conformance alone.
The shell sends `stop` to a server only once it is ready or has ended, since a FIFO drops a line written before its reader opens it, and a stop lost so left the run waiting on that server for good.
Every wait on a server is bounded: a boot and the end after `stop` at `SIGFACTORY_SERVER_SECONDS` (300) from the server's start, one served conformance at `SIGFACTORY_CONFORMANCE_SECONDS` (600).
A step whose server did not boot in time runs alone, a served conformance past its bound fails and sends the later steps of its kind alone, and a server past a bound is killed with its children; each says so in one line, and the run fails.
That check sums the states over the conformances and fails when a conformance judged the whole list, displaced a reached method, or ran a reached method with a body that is not on the list, with one `premise stopped` line each.
The generators load none of the app's gems and run without it.
`metrics/measure.rb --evidence DIR` puts the sums in the history line, with the count of methods that stand on a conformance alone.

`closure_sources.rb` reads a closure back from a lock, with no gem loaded:

```sh
ruby verification/dependencies/closure_sources.rb "$lock" "$cache" "$out/evidence/redirects_conformance.closure" --git /tmp/oss/bundle/ruby/3.4.0/bundler/gems
```

For each line it finds the gem's locked version, reads the method from that version's archive in the cache (after the lock's checksum), from the checkout of a git gem, or from Ruby's own library for `ruby`, and digests it as `method_digests.rb` does.
A line is `same`, `differs`, or `unsourced` with the reason: not in the lock, a path gem, no archive, an archive that does not match the lock, no such file, or no such def. It prints the lines that are not the same and exits 1 when there is one.
`metrics/README.md` has what it found on the targets.

A conformance can mark the calls it observes with `RunEvidence.observing { ... }`; the evidence then also holds `<conformance>.phases`, each method of the closure with the phase it ran in (`setup`, `observed`, or `both`). The checks do not read it; it is for the measurement in `metrics/README.md` ("A smaller unit than the closure").

### A conformance in place of a reader

Each release of a library with another body of a listed method would wait for a reader. A conformance does not wait: it calls the public API on the app's own gems, and its result must fit the contract's model. So a contract names the conformances that observe it:

```ruby
observed_by "redirects_conformance"
```

The names are those of the conformance scripts, as their run evidence is named. A contract whose markers another contract looks up names that contract's conformance.

`pipeline/run.sh` sets `SIGFACTORY_OBSERVED` to `$output/evidence/questions.jsonl`. With it set, a lookup that meets a body that is not on the list does not stop when every contract that holds the marker has an `OBSERVED_BY`. It appends one line, a question: the method, the digest of the body in the archive, the gem, the markers, and each contract with its conformances. `evidence_check.rb` answers each question from the closures in the same folder. The answer is yes when, for each contract, one of its conformances ran the method and the body that ran has the digest of the question. The check then prints the method as `observed`, and the run goes on. It stops on a question with the answer no:

```
premise stopped: queries/portable_model_queries.rb: activerecord lib/active_record/persistence.rb ActiveRecord::Persistence::ClassMethods#create@0: nobody read the body 547c9c4fcb45, and model_query_conformance did not run it
```

Then read the body (`method_review.rb diff`), or make the conformance reach the method. The pipeline runs the check a second time at its end, because a generator after the first check can ask again.

Nothing else changes. Without `SIGFACTORY_OBSERVED`, a body that nobody read stops, because nothing would answer the question. A contract with no `OBSERVED_BY` stops as before, and so does a marker that two contracts hold when one of them names no conformance. A body that was read and refused stops in every case. A method that another definition displaced stops the run, with or without a question.

On 2026-12-14, Ruby 3.4.10, on the shop: with every body on the list, the pipeline asks no question and its results are those of the run before. With the reviewed body of `ActionController::Redirecting#_compute_redirect_to_location` taken off the list, the run passes with the same results and prints the method as observed by `redirect_conformance`. With the body of `ActiveRecord::Persistence::ClassMethods#create` taken off, it stops with the line above. `method_review.rb observed` on that lock: the named conformances run 166 of the 235 methods that the markers reach; 15 contracts name their conformances, and 12 of the 27 contracts that reach a method there name none.

A conformance that runs its cases in a child Ruby, on gems installed from the archives (`assertion_calls_conformance`, `cable_assertions_conformance`, `turbo_test_helper_conformance`, `global_id_conformance`), starts the child with `RunEvidence.child`. The child loads `run_evidence.rb` too and leaves its part under the conformance's name in `<conformance>.parts/`. Once all its children finish, the conformance merges their parts with its own and removes only the files it read and its own empty directory. Other conformances can still be writing their parts. The merged closure is the union, a method that ran with two bodies in two processes stops the run (`two_bodies`), and for each judged method the strongest finding of the processes counts, so a parent that never loaded an owner does not hide what its child found.
The child loads the Prism of the conformance (`SIGFACTORY_RUN_EVIDENCE_PRISM`), not the newest on its gem path, and the conformance refuses a part digested in another form. With token digests, Prism 2.1 gave `Gem.suffixes` another digest than Prism 1.9, which was the first stop on Lobsters; the tree form gives one digest under both.
The evidence then showed that `global_id_conformance` ran its synthetic app on the Rails 8.1.4.1 of the system on Writebook, whose lock takes Rails 8.2 from git. The conformance now activates the locked Rails gems first and leaves its plan unresolved when one is not installed as a gem; Writebook's counts do not move. On the shop, the three closures now hold the methods their contracts read (minitest, actioncable, globalid, activerecord), with the same states for the other conformances and the same results.

On 2026-12-14, Ruby 3.4.10, the shop smoke run and the three targets run in parallel on one cloud container, no conformance stopped, and the error counts are those of the runs without the evidence:

| run | conformances | active | displaced | unreached | unlisted | absent | unsettled | largest closure | errors |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| shop | 21 | 1453 | 0 | 1113 | 0 | 3339 | 143 | model_query_conformance, 3226 | |
| CodeTriage | 22 | 2089 | 0 | 418 | 0 | 3723 | 106 | route_plan_conformance, 3547 | 94 |
| Lobsters | 22 | 1792 | 0 | 506 | 0 | 3894 | 144 | model_query_conformance, 3226 | 309 |
| Writebook | 22 | 1681 | 0 | 572 | 0 | 3939 | 144 | model_query_conformance, 3822 | 256 |

The states are counted once per conformance, so a method that 20 conformances load counts 20 times; `inactive` was 0 everywhere.
The wall time of the whole check, with the three targets in parallel, rose from 181 s to 224 s on CodeTriage, from 218 s to 252 s on Lobsters, and from 285 s to 321 s on Writebook (with the shop smoke run beside it).

Two limits stay: a conformance that forks leaves evidence for the parent only, and a method that `define_method` made is counted for the def around its block.

`method_review.rb reads LOCKFILE CACHE [CONTRACT...]` lists, for each contract, the constants and the option calls in the bodies its markers sit in.
They are the candidates for the contract's `RUN_TIME_VALUES`: keep each that holds data or an option, and leave out a class or a module that the body only constructs, raises, or tests with `is_a?`.

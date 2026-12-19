# Target applications

Each folder here is a submodule: an open source Rails application at a pinned commit.
The research goals measure sigfactory on them ([docs/goals.md](../../docs/goals.md#target-applications)).

In a comparison run, the templates job also checks the disposable copy with both body inference and template checking on. Read `full_check.json` in the templates artifact for the pinned target commit, both switches, the checker, counts and every diagnostic, including the reads folded under an earlier one. The run table still measures the individual settings.

## Run the static portable check on a target

`run.sh` prepares any of the four targets and runs `pipeline/run.sh` on it:

```sh
bash verification/targets/run.sh codetriage /tmp/runs/codetriage-1
bash verification/targets/run.sh lobsters /tmp/runs/lobsters-1
bash verification/targets/run.sh writebook /tmp/runs/writebook-1
bash verification/targets/run.sh campfire /tmp/runs/campfire-1
```

The output folder must not exist yet.
The log goes to `<output folder>.log`, and its last line gives the exit code and the two commits, such as `exit 0: sigfactory 0c9e3d3, lobsters 264d5897`.
The last stage of the pipeline is `with_candidates` in `<output folder>/portable.json`.

The script needs:

- Ruby and Bundler on the PATH, with `LANG=C.UTF-8`. The script writes the running versions into its own copy and leaves the submodule unchanged.
- The network, the first time, to fetch the gems.
- For CodeTriage, a Postgres server and an empty database, named in `SIGFACTORY_POSTGRES_URL`, such as `postgres://<user>:<password>@localhost/<database>`. The conformance of its datetime columns makes and drops a table of its own there. Set the variable in your shell: the script holds no password.
  Lobsters needs no server: its booted copy loads its schema into SQLite.

The script leaves the submodule unchanged.
It keeps its folders under `SIGFACTORY_TARGET_WORK` (`/tmp/sigfactory-targets` by default), one set per pinned commit, and makes them again when the pin moves:

- `static-<commit>`: the files at the pinned commit, which the pipeline reads.
- `booted-<commit>`: a copy with the target's bundle installed, for the conformances that boot the target's own gems (`SIGFACTORY_TARGET_GEMFILE`).
- `shop-<commit>`: the shop fixture's Gemfile with the globalid that the target locks, for the conformances that boot the shop (`SIGFACTORY_CONFORMANCE_GEMFILE`).
- `cache`: the gem archives of the target's lock, checked against the lock's checksums.

Measured on a cloud container with 4 CPUs and scarp, with the folders already prepared: CodeTriage about 7.5 minutes, Lobsters about 8.5 minutes.
The first run adds the bundle installs.

## Read the output of a run

Two tools read `portable.json` of an output folder.
They take the last stage that type checks the files, by its place in the file, and its errors.

```sh
ruby verification/targets/compare.rb /tmp/runs/lobsters-1 /tmp/runs/lobsters-2
ruby verification/targets/groups.rb /tmp/runs/lobsters-2
```

- `compare.rb` prints the errors that only the first run has, the errors that only the second has, the count of each, and the untyped calls of each run. Two errors are the same when their path, line, column, id, and message are the same.
- `groups.rb` puts the errors in groups, largest first: the id and the message with each quoted type or name replaced by `` `_` ``. It prints the count of each group and its first three places.

## The scheduled runs

`.github/workflows/targets.yml` runs `run.sh` on CodeTriage, Lobsters, and Writebook three times a day, and by hand, on the commit of main it starts on.
`numbers.rb` writes one JSON document per target: the commits, `run.sh`'s exit status, the errors of the last stage by id, the untyped calls, and every error with its path, line, column, id, and message.
When `run.sh` passes, the job also runs the gem itself on a copy of the target that `gem_app.sh` makes, as an app runs it after `sigfactory init`, and `own_results.rb` on that copy.
The document then holds `gem`: each line of `sigfactory check --no-baseline`, the untyped calls, and how many of the app's methods and instance variables would get a type, with what that changes.
Before the rounds, `gem.untyped_roots.nodes` counts calls with an untyped receiver by the first node in the receiver chain.
For a method call at that position, `gem.untyped_roots.sends` counts downstream calls by the root method, with no limit on the number of methods.
These counts exclude other failures in `gem.untyped_calls` and do not trace a variable back to its assignment.
It also runs `renamable.rb` on a clone with the gem’s signatures, with tydy at the commit the workflow pins, and holds `renamable`: the verdicts of `summary.json` and the refusals by reason.
A failed run has no counts, only its status and the end of its log.
Every document also holds `stages`, the seconds of each step of the run in order (`stages.tsv` in the output folder: the preparing in `run.sh`, then each step of `pipeline/run.sh`, a conformance and a certificate each its own step; then each step of the job after run.sh, such as `job: gem_app`, `job: rename`, `job: renamable`, and `job: unresolved`), and `conformances_reused`, how many conformances gave back a kept result in place of running.
Last, it checks the copy with both `types_from_bodies` and `check_templates` on (`full_check.rb`) and holds `full_check`: its status and its lines and places. The job reads the target's ledger of graded check lines from the targets branch (`ledger/<target>.jsonl`, `ledger.rb`) to give each place its verdict. The key reads the message without the order of a union's members and the numbers of fresh type variables, which the checker can print another way when other code changed; `ledger.rb rekey` keys a ledger again after the key changes.

From the results of that check, `slots.rb` writes `own/slots/slots.json` and `slots.tsv`: the type slots of the app (each method's result, parameter, and instance variable), how many are typed, and the untyped ones counted by cause, with how many slots each cause alone keeps untyped. A cause is a rule the reason names, or the library method whose untyped result the slot lost its type to; the links between slots come from the reasons' text, so the counts are an estimate, and the file says so. Run it by hand on any `results.json`:

```sh
ruby verification/targets/slots.rb app/.sigfactory/results.json /tmp/slots
```
It also holds `kpi`, the numbers [docs/metrics.md](../../docs/metrics.md) defines, and `keep_runs.rb` copies them into the target's row of `index.json`.
A main run also adds one line to `kpi.jsonl` on the branch, which is never trimmed: the run, the sigfactory commit, and each target's status and KPIs. Each target's measure keeps its document alone, so the run's line is written again from every document the run holds. The pages workflow draws the dashboard from it.
The job keeps the conformance results (`dependencies/conformance_cache.rb`) in a folder that each run restores and saves with `actions/cache`, and removes the ones no run gave back in seven days.
The first scheduled run of the day also runs `run.sh` on each target with no kept result, in a job beside the usual one, and the keep job fails when the two disagree on any number of the pipeline (`numbers.rb same`): the status, the last stage, its errors with their places, and the untyped calls.
The documents are an artifact of the workflow run, and `keep_runs.rb` keeps the last twenty runs on the `targets` branch: `runs/<run>/<target>.json`, `index.json`, and `README.md`, a table of the runs.
Each target is a call of `.github/workflows/target.yml`, whose publish job keeps that target's document and its line of the index as soon as the target's own measure ends (`keep.sh`), so CodeTriage's numbers do not wait for Lobsters'.
In the usual setting two jobs measure a target at once from the same prepared copy, one running the pipeline and one the gem on a copy of the target, and a numbers job joins their folders into the document one job used to write, so a target's numbers come when the slower of the two ends.
A push that the branch refuses takes the new tip and keeps the document again, up to ten times, and is never forced.
The run's name, such as `2026-12-15T1337Z-6511ab9`, is the time the run started and the measured commit.
The keep job runs last and does what needs every target: the table on the run's page, the branch run against main, and `numbers.rb same`.

Read them instead of running a target to get a baseline:

```sh
gh api 'repos/{owner}/{repo}/contents/index.json?ref=targets' --jq .content | base64 -d
gh api 'repos/{owner}/{repo}/contents/runs/<run>/lobsters.json?ref=targets' --jq .content | base64 -d
```

The run before a change is the baseline; the new errors of the change itself are still read from its own run.

To wait for one target of a run you dispatched, give the Actions run id and the target:

```sh
gh run list --workflow targets.yml --limit 3
ruby verification/targets/wait_numbers.rb <run id> lobsters
```

It prints the place of the document and the target's row of `index.json`, as soon as that target is kept, and exits 1 when the run ends without it.
It finds the document by the commit that kept it, which names the Actions run.

## Measure a branch

Do not run a target in your own container to see what a change does.
Push the branch and dispatch the workflow on it:

```sh
gh workflow run targets.yml --ref <branch>
gh workflow run targets.yml --ref <branch> -f targets='["codetriage","lobsters"]'
gh workflow run targets.yml -f ref=<commit>
```

`targets` is a JSON list, and all three targets run when it is empty.
`ref` runs a commit with the workflow of the branch dispatched on, which is main when `--ref` is not given.
To measure one commit, push it to any branch and pass it in `ref`, short or full, such as `gh workflow run targets.yml -f ref=<commit> -f targets='["lobsters"]'`; never pass a commit to `--ref`, which takes a branch or a tag.
The first job of the run turns `ref` into a full commit, and every job checks out that commit, so a branch that moves during the run does not change what is measured.
A `ref` that names no branch, tag, or commit on GitHub stops the run in that first job, with one line that says so, before any target is checked out.
A run of anything but main keeps its documents under `branches/<ref>/<run>/<target>.json` (a slash in the ref becomes a hyphen), and each document names the ref in `ref`.
It never writes `runs/`, `index.json`, or `README.md`, so it never takes the place of a main row.
Each ref keeps its last five runs, and the twenty refs with the newest runs stay.
Each ref has a queue of its own, so a branch run does not wait for a main run.
`switches` sets switches of sigfactory in every target, as space-separated `SIGFACTORY_NAME=VALUE`, such as `gh workflow run targets.yml -f switches="SIGFACTORY_SEND_ARITY=1" -f targets='["writebook"]'`, so a rule that is off by default is measured on, at the same commit as a run without them.
Such a run is kept as the ref `<ref or main>/with-<switches>` (`SIGFACTORY_SEND_ARITY=1` gives `main/with-SEND_ARITY-1`), never as a main run, and a word that is not of that form stops it in the first job.

The run's page compares the branch run with the newest main run.
`compare.rb` prints the same from two kept documents, or from two kept run folders, target by target:

```sh
git fetch origin targets
git worktree add /tmp/kept FETCH_HEAD
ruby verification/targets/compare.rb /tmp/kept/branches/<ref>/<run> /tmp/kept/runs/<main run>
```

For each target both runs hold, it prints the gem's check lines and untyped calls, every check line that one run alone has, the methods tydy can rename (all asked, and those whose name nothing outside fixes), the refusals by reason, and the errors of the pipeline's last stage that one run alone has.
A failed run is named with its exit status, in place of counts.

Each run also keeps, for 7 days, an artifact `blockers-<target>` with `blockers.jsonl`, every refused method with its reasons, which the documents only count:

```sh
gh run download <run id> -n blockers-lobsters -D /tmp/blockers-lobsters
```

## Writebook

Writebook's lock has no checksums, and it locks Rails from git.
`run.sh` handles both:

- The pipeline reads a copy of the lock that `dependencies/anchor_lock.rb` writes, with the digests that RubyGems publishes and the archives of the git gems built at their commits ([the archive notes](../dependencies/README.md#anchoring-a-lock-without-checksums)). The booted copy adds the checksums RubyGems publishes for the other platforms. It installs the bundle in frozen mode so a new resolution cannot drop a source package.
- The shop's bundle has another Rails, so the conformances that boot the shop would run other bodies than the ones the pipeline reads. A target that locks another Rails than the shop lends its own Gemfile and bundle to them, in a copy under `shop-<commit>`. The copy puts the default gems in a separate group so the shop can load Rails without starting the target's engines.
- The booted copy loads its schema into SQLite, as Lobsters does.

The Rails of Writebook is a newer one than the shop's, so some method bodies that the contracts stand on differ from the reviewed ones. `dependencies/method_review.rb diff <static>/Gemfile.lock <work>/cache <shop cache>` prints each with its diff, and a body goes on the list only after its diff is read against the claim.

## Campfire

The test environment loads libvips during boot, so install the shared library before the first run.
The script checks the lock and uses the pinned Rails checkout as it does for Writebook.
It loads the schema into SQLite in the test copy. The schema load needs no Redis server.

## Count what tydy can rename

`rename_app.sh` makes a plain Git clone at the pin and copies in the Steepfile, config, bundle files and signatures from the app after `sigfactory init`.
`renamable.rb` asks about each distinct method defined under `app/` and `lib/`. It deals the methods out to one tydy process a processor (`--workers N` sets how many), each answering every Nth method, and merges their answers into `refs/` in the order the methods were found; it stops when an answer is missing or comes twice. Tydy searches the checked files and also the Ruby files and templates Git lists, including untracked files Git does not ignore. The old portable folder left out files outside the check.

The first share counts every method asked about. The second drops names fixed by an outside use, including routes among the assumptions. A refusal counts once under the first reason that applies (missing type, unchecked file, interface, fixed name, other). Folder and interface counts include all blockers, once per method per folder or interface. Template lines count blockers.
The job artifact `free_refusals.json` counts each refused free name once by the first blocker in the first matching group. It names the source of a missing type or the folder of an unread file and keeps up to three examples per group. Failed queries count separately. The `places` map keeps every blocker for each refused free method as `[path, line, reason, source, fix]`. The source is where the receiver lost its type or the reason with names removed. Group all the places for one method to see whether one fix clears them all. The published summary omits examples and places.

A manual Targets run with `compare` saves six summaries under `comparison` in each target document. `shipped` uses the contracts, `bare` leaves them out, and `off` and `on` set body types. The main table compares shipped-off with templates. A missing setting means its summary was unavailable. `interface_matches` gives up to 30 locations where the same method and line had an untyped receiver with body types off and an interface with them on. Check the call itself when the line holds several.

The templates comparison keeps shipped contracts and leaves body types off, like shipped-off.
The templates-on comparison is the same with body types on, as shipped-on runs them. It is the setting a user who wants every type turns on: with body types off, every variable a template reads stays untyped.
It sets `Sigfactory.check_templates = true`, writes the folder of `sigfactory templates` from the app, and passes it to tydy with `--templates`, so tydy decides a template line from the calls the checker found in its compiled Ruby.
The table gives the checked and compiled file counts, the rename share and the number of template refusal lines.
The rename tool still searches the original text in both runs, so a typed call alone need not remove a refusal.

The run repeats the rename after the full check with tests. Read `renamable_tests` and the table's `free with tests` beside the usual free share. This check includes body types and templates too. The two shares alone do not isolate the effect of tests. The blockers artifact keeps this run's verdicts and first reasons under `tests/`. If the full check or rename failed, the status says so and there is no share.

The second clone takes the full check's signatures. Scarp reads the Steepfile from `sigfactory checked --frozen`, so an ordinary test file joins the same target as in the check. A file the checker skipped still counts as unread. An unresolved call in a file it read still blocks the rename.

Every setting also hands tydy the noted texts: the Ruby files with the notes the gem adds for its own checker (`@type self` and the like), which `sigfactory checked` writes (and `sigfactory templates` in the templates setting), with the checker's calls over them. tydy reads those calls in place of the plain files' calls, so a call that only a note resolves is decided as the gem's check decides it. `noted_files` counts them. A bare setting writes them with no shipped contracts, as its signatures are written.


The shipped-on comparison also records `check`. Its `places` count includes every JSON entry before a baseline, `lines` counts the printed lines after folding, and `groups` counts first reads with at least one later read.
The job runs the gem on its own copy before and after it turns on body inference. `check.before` gives the same counts with the switch off. `check.added` and `check.removed` count unmatched JSON entries. Each path, diagnostic id and message matches once per occurrence, even if the line moved. For the actual rows, open `changes.json` in the seven-day `comparison-<target>-shipped-on` artifact.
The same summary gives `parameters.typed`, `parameters.untyped` and the ten most frequent reasons for an untyped parameter under `parameters.reasons`. These come from the body rounds, separate from the probe.

The shipped-on comparison includes `controller_variables` for up to 15 controller variables that block the most distinct methods.
Each entry lists the methods, the decision from the body rounds, the writes with their types and the first read that may come before a write.
A missing decision or write is a gap in the evidence.
An empty list means the report found no such blockers.
To repeat the join on the same settled copy and rename answers, run `bundle exec ruby verification/targets/controller_variables.rb APP RENAME RENAMABLE` before the job removes them.

Last, the shipped-on job runs the body rounds again on the same copy, once with Steep and once with scarp built at the commit the workflow pins (`SCARP_COMMIT`, or the `scarp_commit` input), with `compare_rounds.sh`.
The seven-day `rounds-<target>` artifact holds the decisions of each (`steep.json`, `scarp.json`), each run's log, `diff.txt` with every method, instance variable, and parameter whose decision differs or that one side alone decided (`results_diff.rb`), and `summary.json` with the counts and the seconds of each run.
The summary says `same` when both checkers decide the same names and types. When both leave a name untyped for different reasons, `diff.txt` lists both reasons under `reason` and the summary counts them under `reasons`.
Only the body rounds of shipped-on and templates-on use the pinned scarp binary. The checks before and after inference and all other modes keep their usual checker.

It runs `scarp check --format=json --calls` once in the `checked` folder, then `tydy refs` with those calls for each method, which writes nothing.
`scarp` must be on the PATH, and the scarp binary needs the rbs gem it was built with (`SCARP_RBS_DIR`).
Each answer stays under `refs/` in the output folder, so a second run asks only the methods that are left; `--summary-only` reads them again.
`summary.md` holds the verdicts, the reasons grouped with their names taken out, and where an untyped receiver lost its type, by the methods it blocks. `summary.json` holds the verdicts and the refusals by reason.
One `tydy refs` takes several seconds on a real app, so a target with a thousand methods takes about half an hour.

## Count what the checker's own result types would change

`own_results.rb` asks what would change if the gem wrote, for each method of the app's own classes, the result type the checker gives its body, and for each instance variable the types the code assigns to it:

```sh
ruby verification/targets/own_results.rb <app> /tmp/own-results/codetriage
```

The app is a copy where `sigfactory init` ran, with sigfactory and scarp in its bundle and the database the app's config names.
`verification/targets/gem_app.sh <target> <new folder>` makes one from the booted copy that `run.sh` prepared, and writes `<new folder>.env`, which puts scarp on the PATH and sets `SCARP_RBS_DIR`.
`scarp` must be on the PATH (`SCARP_RBS_DIR` as above).
The script works on a copy in the output folder, and never changes the app.
Each round declares every untyped result and every undeclared instance variable as a class of its own, reads the type from each refusal, writes the types it found to `sig/own_results/`, and runs `sigfactory rbs`. It stops when a round finds nothing new.
A variable not written in `initialize` gets `nil` in its type.
`summary.json` holds the rounds, the counts typed, and the untyped calls and the lines of `sigfactory check --no-baseline` before and after.
`report.json` holds the lines that came and went by kind with five lines each, the top ten reasons a result stayed untyped, and, for each controller variable whose type holds nil, each read and whether it runs after a `before_action` that writes the variable on every path that goes on.
`--report <output folder>` writes `report.json` again from a finished run.
A run takes about a minute on a target with 800 methods.

## Split the typed methods by the hypotheses they stand on

`gamma_split.rb` says which typed methods of an app stand on the booted app's facts and the core and standard library signatures alone, and which stand on a hypothesis about a library: a sentence a shipped contract assumes, as `sigfactory assumed` prints it.

```sh
ruby verification/targets/gamma_split.rb <app> /tmp/gamma/codetriage [--measure gem|own] [--each]
```

The app is a copy as `own_results.rb` takes it, with `Sigfactory.types_from_bodies = true`.
The script writes `sigfactory rbs` again in two copies: one as the app is, and one whose `config/sigfactory.rb` withdraws every shipped hypothesis with `Sigfactory.does_not_hold`, which is what an app that says none of them holds gets.
A method typed in both is unconditional; one typed only in the first is conditional.
`--measure gem` (the default) counts the methods the gem's rounds type; `--measure own` adds what `own_results.rb` types on top in each copy.
`--each` also withdraws each hypothesis the app lists alone, and gives each conditional method its Γ: the hypotheses whose withdrawal takes its type away. A method typed on either of two hypotheses has an empty Γ there, and `by_gamma_size` counts it under 0.
`split.json` holds the counts, `typed_only_withdrawn` (a type that stands only with hypotheses withdrawn, which should never happen), and the methods of each kind.
A contract that assumes no sentence stands on reviewed bodies alone and is not withdrawn.
The two copies take about 30 seconds on CodeTriage with `--measure gem`; `--each` writes one more copy per hypothesis the app lists.

## Hold a plain gem's types from bodies to its hand-written types

`plain_answers.rb` reads what the rounds decided on a gem with no Rails app (its `.sigfactory/results.json`, written with `Sigfactory.types_from_bodies = true`) against the types its authors wrote, which are the answer key:

```sh
ruby verification/targets/plain_answers.rb <copy>/.sigfactory/results.json <copy> <checkout>/sig <checkout>/sig-deps
```

The copy is the gem without its generated signatures, and the folders after it are the gem's own signature folders, which hold the key.
Per method result, instance variable, and parameter it prints the count of each verdict: the same type, a wider one, untyped, a narrower one, one with an alias it cannot expand (such as `Prism::node`), a different one, and the key's own `untyped`, `void`, or no key at all.
Each narrower and each different line is printed in full: one of the two types is wrong.
Wider and narrower are read from the members of the two unions, with `untyped` inside a type holding anything, a class holding its literals, and `Array[X]` holding a tuple of X; a subclass against its class prints as different.
It then counts the ten most common reasons for untyped, with the code and places taken out, and the fields of the records the gem defines with literal members, with how many of them every call of `new` fills.
A parameter that the key writes with no name, as a `#:` comment does, has no key.

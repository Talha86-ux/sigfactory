---
name: sigfactory-ci-speed
description: Make sigfactory's CI, its test suite, or a sigfactory command such as `sigfactory rbs` faster while every result stays the same. Use when CI or a measurement is slow, when choosing the next speed-up, or when profiling a slow run.
---

# Make sigfactory faster with the same results

Work from the sigfactory root. Read [the repository instructions](../../../AGENTS.md) first: its rules on `lib/`, the generated signatures, and the changelog apply to every change here.

## The goal and its limits

- Speed comes from the code and the tests doing less work. Keep every supported Ruby in the matrix, every test, and every check. Do not skip, shorten, or weaken a test to save time.
- A speed-up changes no output. The signatures, `results.json`, the diagnostics, and the test results stay byte for byte the same.
- A cache inside `lib/` can hand back a stale answer. Key it on every input of the work it replaces, name those inputs in the pull request, and ask for a soundness review of the key.

## 1. Find where the time goes

Start from a number, not from a guess.

- CI: list the jobs of a run with their times.

  ~~~sh
  gh api repos/meganemura/sigfactory/actions/runs/RUN_ID/jobs \
    --jq '.jobs[] | [.name, .started_at, .completed_at] | @tsv'
  ~~~

  `.github/workflows/ci.yml` has the jobs: `changes`, `test` (two shards for each Ruby), `collection`, `types`, `scarp`, `probes` (four shards), and `CI passed`, which waits for all of them. The longest job sets the wait.
- The test suite: `bundle exec bin/test` keeps each test's time in `tmp/test-times.json`. Sort it to see the slowest tests.

  ~~~sh
  ruby -rjson -e 'JSON.parse(File.read("tmp/test-times.json")).sort_by { -_2 }.first(20).each { puts "%7.2f  %s" % [_2, _1] }'
  ~~~

  Most of the time goes to booting the shop fixture and to the type checker. A test that boots a copy of the shop costs seconds; a pure test costs milliseconds.
- `sigfactory rbs` on an app: the run has stages (the facts boot, the rounds of types from bodies, the checked files). Time each before you choose one. On a large app the rounds take most of the time.
- The probes job: `bin/probe` keeps each row in a cache keyed by the trees of `lib/`, `exe/`, the lock, and the text of `bin/probe`. A change to `bin/probe` itself makes every row cold.

## 2. Reproduce the slow run here

A number from another machine is a hint. Reproduce it before you change code.

- To time `sigfactory rbs` on an app without its boot, take a copy of the app after `.sigfactory/facts.json` is written. The facts stay cached while their inputs do not change, so the run starts at the rounds. Run it from the copy with sigfactory's own bundle:

  ~~~sh
  BUNDLE_GEMFILE=/path/to/sigfactory/Gemfile RAILS_ENV=test \
    bundle exec ruby -I/path/to/sigfactory/lib /path/to/sigfactory/exe/sigfactory rbs
  ~~~

  Use the Ruby the app pins. Keep a copy of `sig/sigfactory/` and `.sigfactory/results.json` from the first run to compare with later.
- Time with several runs, and compare the median. `hyperfine` does this when it is installed; else run the command three times with `time`.

## 3. Profile

Use vernier for wall time in Ruby. It is not in the Gemfile, so install it outside the bundle and leave `Gemfile.lock` as it is:

~~~sh
GEM_HOME=/tmp/vernier-gems gem install vernier
cat > /tmp/vernier_hook.rb <<'RUBY'
$LOAD_PATH.unshift(*Dir["/tmp/vernier-gems/gems/vernier-*/lib"])
require "vernier"
Vernier.start_profile(out: "/tmp/profile.json")
at_exit { Vernier.stop_profile }
RUBY
RUBYOPT="-r/tmp/vernier_hook.rb" bundle exec ruby -Ilib exe/sigfactory rbs
~~~

The output is a Firefox profiler JSON. Open it in the profiler, or sum the self time by function from its `stackTable` and `samples` with a short Ruby script. Install vernier once for each Ruby you profile, since it has a native part.

## 4. Change the code

Shapes that gave real gains before:

- A lookup that scans every namespace or every file for each question, which grows with the square of the app. Build an index once and read it.
- Work done for every item when only some need it, such as a digest of every method body. Compute it on the first read.
- The same file parsed or the same path resolved many times in a run. Keep the result for the run.
- A child process run again with the same inputs, such as the type checker inside one round. Reuse its answer while a digest of all its inputs is the same.
- Tests that one machine runs in a row. `bin/test --shard=I/N` splits them over N machines, and the times file deals the slow ones out first.

Measure each change alone. Drop one that does not move the number, even if it looks faster.

## 5. Prove the results did not change

1. Compare the output of the reproduced run before and after the change: `diff -r` of `sig/sigfactory/`, and `cmp` of `.sigfactory/results.json`.
2. Run the whole suite once: `bundle exec bin/test`.
3. Run `bundle exec rbs-inline --output=sig/generated lib` and `bundle exec steep check`, and commit the regenerated `sig/generated/` with the change.

## 6. Hand it on

- One purpose for each pull request. Give the number before and after, the command, the Ruby, and the machine (cores and memory).
- A speed-up a gem user can notice, such as a faster `sigfactory rbs`, adds a file under `changelog/unreleased/`. A change to CI alone adds none. `changelog/README.md` has the form.
- A change that adds a cache in `lib/` lists every input its key reads, so a reviewer can check that nothing is left out.

## Traps

- In `bin/test`, a local variable at the top level that has the name of a block parameter is captured by every `runnable_methods` closure. Give top-level locals names of their own.
- `ObjectSpace::WeakMap` has no signature in rbs 4.2, so Steep refuses code that uses it unless you add one under `sig-deps/`.
- A `Data` instance is frozen. A memo on one needs a holder made outside it.
- A cache of many small files on a network folder is slow and can hit the folder's file limit. Keep such caches on the local disk, as `bin/probe` does by default (`~/.cache/sigfactory/probe`).
- A PR's CI runs on the merge with its base. A speed number from your branch alone can differ from what CI shows after a rebase.

## Improve this skill

After the work, follow [Keep a skill current](../README.md#keep-a-skill-current): add the speed-ups that worked, the ones that did not, and the traps you hit, with numbers.

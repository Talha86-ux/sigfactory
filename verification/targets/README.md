# Target applications

Each folder here is a submodule: an open source Rails application at a pinned commit.
The research goals measure sigfactory on them ([docs/goals.md](../../docs/goals.md#target-applications)).

## Run the static portable check on a target

`run.sh` prepares CodeTriage or Lobsters and runs `application/portable_check.sh` on it:

```sh
bash verification/targets/run.sh codetriage /tmp/runs/codetriage-1
bash verification/targets/run.sh lobsters /tmp/runs/lobsters-1
```

The output folder must not exist yet.
The log goes to `<output folder>.log`, and its last line gives the exit code and the two commits, such as `exit 0: sigfactory 0c9e3d3, lobsters 264d5897`.
The last stage of the pipeline is `with_candidates` in `<output folder>/portable.json`.

The script needs:

- Ruby and Bundler on the PATH, with `LANG=C.UTF-8`. Both targets pin another Ruby and Bundler; the script writes the running ones into its own copy, never into the submodule.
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

## Writebook and Campfire

`run.sh` does not prepare them yet: their locks have no checksums, so the pipeline needs an anchored lock first.
The skill's "Set up a target application" section has the steps by hand.

## Count what tydy can rename

`renamable.rb` asks tydy, for every def under `app/` and `lib/` of a run's `checked` folder, whether it can rename the method with the signatures of that run alone:

```sh
ruby verification/targets/renamable.rb /tmp/runs/codetriage-1 /tmp/renamable/codetriage-1 --tydy <tydy checkout> --jobs 4
```

It runs `scarp check --format=json --calls` once in the `checked` folder, then `tydy refs` with those calls for each method, which writes nothing.
`scarp` must be on the PATH, and the scarp binary needs the rbs gem it was built with (`SCARP_RBS_DIR`).
Each answer stays under `refs/` in the output folder, so a second run asks only the methods that are left; `--summary-only` reads them again.
`summary.md` holds the verdicts, the reasons grouped with their names taken out, and where an untyped receiver lost its type, by the methods it blocks.
One `tydy refs` takes several seconds on a real app, so a target with a thousand methods takes about half an hour.

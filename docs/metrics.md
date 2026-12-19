# Metrics

These are the numbers that say how far sigfactory is from [the goal](goals.md#the-goal).
Each run of [the Targets workflow](../.github/workflows/targets.yml) writes them for each target application, under `kpi` in the target's document (`verification/targets/numbers.rb`, from `verification/targets/kpi.rb`).
`keep_runs.rb` copies `kpi` into the row of the target in `index.json` on the `targets` branch, so a chart reads one file.

## Rules for every number

- A number that the run cannot give is `null`, and its group names why under `reasons`, by the key of the number. A missing number is never zero.
- `kpi.version` says which definitions the numbers follow. It goes up when a definition changes, so a chart never joins two meanings.
- The numbers come from what the run already holds. `kpi.rb` runs nothing and writes nothing, so a kept run folder gives the same numbers again.
- `health` holds the exit status of the run (`run`), of the gem on a copy of the target (`gem`), and of `renamable.rb` (`renamable`). Read it first: a group whose step failed is all `null`.

## A. Rename (`rename`)

The share of the application's methods that tydy renames with sigfactory's signatures alone ([the yardstick](goals.md#the-yardstick), number 1).

| Key | Meaning |
| --- | --- |
| `methods` | The methods `renamable.rb` asked tydy about |
| `fixed_names` | Those whose name is fixed from outside the code: an action a route names, `initialize`, a hook a library looks up by name |
| `renamable` | The methods tydy renames, with or without other assumptions |
| `free_renamable` | The renamable methods whose name is not fixed from outside |
| `share_of_all` | `renamable / methods` |
| `share_of_free` | `free_renamable / (methods - fixed_names)` |
| `goal_share_of_free` | The goal for `share_of_free`: 0.9 |

## B. Check lines (`check`)

The goal is that every line `sigfactory check` prints is true: false lines are zero.

| Key | Meaning |
| --- | --- |
| `lines` | The lines with every switch on: `types_from_bodies` and `check_templates` (`full_check.rb`, in the daily run) |
| `places` | The places of those lines: a line that one finding repeats at other places counts once in `lines` and at each place here |
| `real`, `false`, `unsure`, `asks`, `ungraded` | The places by the verdict the ledger of graded check lines gives them. They add up to `places` |
| `switches_off` | The lines with every switch off, as an app gets them after `sigfactory init` |
| `types_from_bodies` | The lines with types from bodies on |

The ledger is `ledger/<target>.jsonl` on the targets branch (`verification/targets/ledger.rb`).
Use `asks` when the checker asks for a type. A graded `Ruby::UnannotatedEmptyCollection` marked `false` also counts as `asks`. The warning stays in the check.
A place keeps its verdict while its file, its diagnostic, its column from the first non-blank character, and the text of its line and the lines on each side stay the same; the line number is not part of it.
So a line that moved keeps its verdict, and a place whose code changed is `ungraded` until someone grades it again.
A place in a template at line 0, whose line the template's handler did not give, stands on the text of the whole file.
To grade, list the ungraded places of a run's `full_check.json` with `ledger.rb ungraded`, fill in `verdict` (`real`, `false`, `unsure`, or `asks`), `cause`, and `ticket`, and load the table with `ledger.rb add`.

### The tests (`check_tests`)

The same keys as `lines`, `places`, `real`, `false`, `unsure`, `asks`, and `ungraded` above, for the places in `test/` and `spec/` only, with `check_tests` on too (`full_check.rb --tests`, after the app's check).
They stay apart from `check` until they are graded, so the goal does not move with lines no one has read.
The ledger keys them as it keys the app's, and `numbers.rb` says how long that check took (`full_check_tests.seconds`).

### Everything on (`everything_on`)

Goal 2 and goal 1 with everything on that the run turns on at once: `types_from_bodies`, `check_templates`, and `check_tests`, with the rename stage reading the tests and the compiled templates of that check.
The daily run already makes these numbers: after the check of the tests, it renames again on the files and signatures of that check (`renamable_tests` in the run's document).
So this group adds no pass of its own.

| Key | Meaning |
| --- | --- |
| `methods`, `fixed_names`, `renamable`, `free_renamable`, `share_of_all`, `share_of_free`, `goal_share_of_free` | As in `rename`, from the second rename |
| `switches` | The switches that were on |
| `check_lines`, `check_places`, `check_real`, `check_false`, `check_unsure`, `check_asks`, `check_ungraded` | `check` and `check_tests` together. A count is the sum where both sides have it, and `null` otherwise |
| `seconds` | What the second rename adds to the job (the `rename_tests` and `renamable_tests` steps) |
| `check_db` | `null`: no run turns `check_db` on yet |

`share_of_free` here and in `rename` do not ask about the same names: once the templates are read, a name that a template holds is no longer fixed from outside.

## C. Hand-written signatures (`hand_written`)

| Key | Meaning |
| --- | --- |
| `signature_lines` | Lines of the application's own `sig/**/*.rbs`, outside `sig/sigfactory/`, that are neither blank nor a comment |
| `methods_typed` | The application's methods that sigfactory types with types from bodies on |

## D. Types (`types`)

With types from bodies on: `methods` and `methods_typed`, `ivars` and `ivars_typed`, and `untyped_calls`, the calls in the checked code whose receiver is still untyped.

### What the types stand on (`gamma`)

[`gamma_split.rb`](../verification/targets/README.md#split-the-typed-methods-by-the-hypotheses-they-stand-on) writes the signatures again in a copy of the app whose config withdraws every hypothesis a shipped contract assumes, and compares the methods the gem's own rounds type in the two copies.

| Key | Meaning |
| --- | --- |
| `methods_typed` | The methods the gem's rounds type, with types from bodies on |
| `unconditional` | Of those, the methods still typed with every hypothesis withdrawn: they stand on the booted app's facts and the core and standard library signatures alone |
| `conditional` | The methods typed only while the hypotheses hold |
| `hypotheses` | The sentences the shipped contracts assume, all withdrawn in the second copy |
| `typed_only_withdrawn` | Methods typed only with the hypotheses withdrawn; withdrawing a premise should never add a type, so this is 0 |

The counts are of the gem's rounds, not of `own_results.rb`, so `methods_typed` here can differ from the one of `types`.

### The type slots (`slots`)

A type slot is a place in the app's own code that can hold a type: a method's result, a parameter, or an instance variable.
The job writes `slots/slots.json` under `own_results.rb`'s folder, and this group keeps these keys of it; without the file each key is null with the reason.

| Key | Meaning |
| --- | --- |
| `total` | Every slot of the app's own code |
| `typed` | The slots the gem writes a type for, with types from bodies on |
| `by_kind` | `total` and `typed` for each kind: `results`, `parameters`, `ivars` |
| `gamma` | Of the typed slots, `unconditional` (on the booted app's facts and the core and standard library signatures alone) and `conditional` (also on a hypothesis a shipped contract assumes); the two add up to `typed` |
| `causes` | For each cause that keeps a slot untyped, its name (`cause`), the slots it keeps untyped (`untyped`), and the slots it alone keeps untyped (`freed_alone`), which get a type once it goes away |

## E. Refusals (`refusals`)

| Key | Meaning |
| --- | --- |
| `refused` | The methods tydy refuses to rename |
| `by_group` | Those methods by the first group of reasons that applies: no type, a file the checker did not read, a type too wide, a name fixed from outside |
| `by_reason` | Those methods by each reason tydy gave |
| `freed_if_one_kind_went_away` | For each kind of reason, the methods that kind alone holds back (`refusal_sets.json`) |

## F. Code read (`read`)

| Key | Meaning |
| --- | --- |
| `ruby_files` | The `.rb` and `.rake` files of the target's checkout, outside `vendor`, `node_modules`, `tmp`, `log`, and `.git` |
| `ruby_files_read` | Those the checker typed (`calls.json` of `renamable.rb`) |
| `templates`, `templates_compiled` | `null`: only the templates mode of a compare run compiles the templates |
| `routes_compiled` | `null`: the checker does not read compiled routes yet |

## G. Trust (`trust`)

What the gem and `verification/` stand on, read from the sigfactory commit the run measured. It is the same for every target of a run.

| Key | Meaning |
| --- | --- |
| `shipped_contracts` | The contracts in `lib/sigfactory/contracts.json` |
| `contracts` | The contract folders `verification/contracts/INDEX.md` lists |
| `shipped_contracts_by_gem` | The shipped contracts of each gem, by the gem their name starts with |
| `lean_models`, `lean_theorems`, `lean_sorry`, `lean_axioms` | As [the daily metrics](../verification/metrics/README.md) count them |
| `lean_theorems_by_part` | The Lean theorems of each part of `verification/`: `lean` (the rules of the pipeline), `contracts/gems/<gem>`, `contracts/shapes` (the rules on Ruby's own shapes), and `contracts/shared` |
| `premises` | The counts of `verification/metrics/premises.ratchet.json`, which may only go down |

## H. Speed (`speed`)

| Key | Meaning |
| --- | --- |
| `rbs_cold_seconds`, `rbs_warm_seconds`, `check_seconds` | `null`: the run does not time sigfactory's own commands yet |
| `stage_seconds` | The sum of the steps of `run.sh` (`stages.tsv`, without the job's own `job: ` lines after it). Steps that run side by side each count, so it can be more than `job_seconds` |
| `job_seconds` | From the start of the run to the end of `numbers.rb` |

## The dashboard

[The pages workflow](../.github/workflows/pages.yml) draws these numbers on [the project page](https://meganemura.github.io/sigfactory/) after each Targets run on main, once a day, and by hand.
`verification/metrics/dashboard.rb` reads `kpi.jsonl` on the `targets` branch: one line per main run, written by `keep_runs.rb` and never trimmed, so the charts go back further than the twenty kept runs.
The page draws at most ten charts, chosen to say what sigfactory gives an app, with one line per target:

- Type slots: the share of the slots with a type, with the roadmap's gates at 70% (phase 2) and 100% (phase 3), and under it the counts by kind, what the typed slots stand on, and each cause with the slots it alone keeps untyped in each target (`slots`).
- Types: the share of the app's own methods with a type and the calls on an untyped receiver (`types`), with what the gem's types stand on under the first (`gamma`).
- Truth of the check: the false findings and the share of places with a verdict, on the app and its tests together (`everything_on`).
- Reach: the share of Ruby files the checker reads (`read`).
- Evidence: the shipped contracts and the Lean theorems (`trust`), which are the same for every target, each with the latest count split by gem or by part.
- Rename (goal 2): the two renamable shares of free names, folded under the charts.

The type slots and the false findings are also big numbers at the top.
A run whose commit holds a merged change whose soundness or run-time review issue is still open is preliminary. The pages workflow asks `bin/review-pending --json --all` when it builds the page, since a review that ends later makes the run official, and stops when it cannot read the list, so the published page stays. The page leads with the newest official value and shows a preliminary one beside it, with the number of changes it awaits, dashed and hollow in the charts.
Each chart has a table with the last value of each target and its change over a day. Hover a run to see each target's value there.
A failed run is not drawn: a line goes on from the run before, a value from an earlier run says its time, and the folded health table lists the last twenty runs.
A number that a run does not have shows its reason, never a zero. Every other number of this document stays in `kpi.jsonl` and in each run's document.
The same workflow writes the README badges from the last run that did not fail: the share of methods with a type and the false findings. The Lean theorems come from the latest run, since a run that failed on an app still counts them. `badge-rename.json` is still written for links to it.

The daily metrics workflow, which published the page before, is gone. Its Lean counts are the `trust` group, and it built the Lean models every day, which the pipeline of each Targets run does as well.

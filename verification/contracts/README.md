# Contracts in folders of their own

A contract here is one folder. The pipeline finds the folder, and no shared file names the contract.
Two sessions that add two contracts change no file in common, but for one sorted line a method in [the reviewed list](../metrics/premises.lock.json).

Most contracts still sit in the area directories beside this one ([the index](../README.md#layout)), each with lines of its own in `application/portable.rb`, `application/portable_check.sh`, and `check.sh`.
They move here one at a time. A new contract starts here.

## Where a contract goes

```
contracts/
  gems/<gem name>/<contract>/    what the code of one gem gives: actionpack, activerecord, devise, ...
  shapes/<rule>/                 what a shape of code gives in any application: a reader, a delegate, ...
```

- `gems/` is one flat list. The gems of Rails and every other gem sit side by side, each under the name its Gemfile.lock gives it.
- A contract under `gems/<gem name>/` runs only for an application whose lock holds that gem.
- A contract that reads several gems goes under the gem that defines the method it types.
- `shapes/` holds rules that are true of Ruby code of a given shape, whoever wrote it. Nothing about one application goes here or anywhere in this repository.
- A contract has one name, in lower case with underscores, and no other contract has it: the name is a file name, a Ruby constant, a Lean module, the name of the conformance in the run evidence, and a folder of the output.

## What a folder holds

For a contract named `stamp_reader` (constant `StampReader`):

| File | What it is | Needed |
| --- | --- | --- |
| `README.md` | What the contract claims, what it stands on, and what it assumes | yes |
| `stamp_reader.rb` | `Contracts::StampReader`: the premises and `render` | yes |
| `StampReader.lean` | The Lean model: a theorem for every application, and a checker for what differs by application | yes |
| `stamp_reader_conformance.rb` | Runs the model's cases through the application's own gems | when the model prints cases |
| `stamp_reader_certificate.rb` | Writes the Lean check of one run from the contract's output folder | when the signatures differ by application |
| `*_test.rb` | Tests, among them the one that shows the certificate can fail | yes |

These are the five parts of a contract: when it applies (the premises), what it writes (the RBS), why that is right (the Lean theorem and checker), whether the gems agree (the conformance), and the test that fails when the type is taken away.
[`gems/actionpack/strong_parameters/`](gems/actionpack/strong_parameters) is the one to copy.

## The contract module

```ruby
module Contracts
  module StampReader
    AFTER = "formatted"                     # optional, see "Order"
    OBSERVED_BY = %w[stamp_reader_conformance].freeze
    RUN_TIME_VALUES = { ... }.freeze
    FILES = { "parcel_post" => { "lib/parcel_post/stamp.rb" => ["ParcelPost::Stamp#code: @code"] } }.freeze

    def self.render(run) = [signatures, report]
    def self.probe(signatures, report) = count   # optional
  end
end
```

- `render(run)` gets a `Contracts::Run`: `root` (the application), `files` (its checked files by path), `lock` (the text of its Gemfile.lock), `cache` (the folder of locked gem archives), `output` (the run's folder), `folder` (this contract's folder in it), `report` (what the stages before it found; a folder contract's own report is at `report[:contracts][:its_name]`), and `text` (the signatures so far).
  It gives the signatures with its own added, and a report. A contract that does not apply gives `run.text` as it is, and says why in the report (`unresolved:`).
- `probe(signatures, report)` checks a small class of its own against the signatures and gives the number of calls the checker refused. It raises when the refusals are not the ones it expects, so each run shows that the signature refuses a wrong use. `Portable.measure` does the check.
- The premises are the ones every contract has ([the rules](../README.md#what-a-contract-stands-on)): marker lines that name their method, `RUN_TIME_VALUES`, and `OBSERVED_BY`. `PortableParameters.sources(lock, cache, files:)` reads the locked files by their markers and stops the contract when a method may not stand.
- A new contract adds nothing to the counts that `metrics/premises.rb --check` holds.

## What the pipeline does with a folder

`application/portable_check.sh`, for each contract that the application's lock calls for (`list.rb` gives them):

1. With a `_conformance.rb`: `lean --run` on the model writes `cases.txt`, and the conformance runs on it in the root of a booted application, with the run evidence. Its output is `observations.txt`. It stops the run when the gems disagree with the model.
2. `application/portable.rb` calls `render` at the contract's place, and writes `signature.rbs` (the signatures after this contract) and `report.json`.
3. `rbs validate` reads `signature.rbs`.
4. With a `_certificate.rb`: the writer gets the contract's output folder and writes `Checks.lean` there, which imports the model by its name. Lean builds the model and checks the file.
5. `probe` runs with the others at the end.

All of it lands in `<output>/contracts/<name>/`.

`check.sh` builds each Lean model and runs each `*_test.rb` of each folder.

## Order

A contract reads the signatures of the stages before it. `AFTER` names the stage it follows, or another folder contract:

| Place | What is declared there |
| --- | --- |
| `formatted` | Models, the test helpers, and the value stages. Before routes, cookies, redirects, and responses. |
| `with_application` | Everything the chain in `application/portable.rb` writes. This is the place of a contract with no `AFTER`. |

Two contracts at the same place run by name.
An `AFTER` that names neither a place nor a contract stops the run before any conformance.

## A certificate

Follow "Say what a Lean proof holds for" in [the skill](../../.agents/skills/sigfactory-lean-verification/SKILL.md).
In short: the model proves a checker for every application, the writer decodes the two sides of one run and compares nothing itself, the two sides come from two places, and a test runs the writer and Lean on made-up folders where the subject is taken away.

## What the layout does not give yet

Ask on the ticket before you work around one of these. Each is a change to the shared files, and one session makes it.

- A conformance that needs a plan from the lock, and not the model's cases.
- A conformance that must run on the target's own bundle because the shop does not hold the gem.
- A Lean model that imports another model.
- A place in the order between two stages that the table above does not name.
- Annotated copies of the checked files (a contract that changes what the checker reads, not the signatures).

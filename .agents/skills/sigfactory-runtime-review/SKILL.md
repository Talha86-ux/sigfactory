---
name: sigfactory-runtime-review
description: Check, after a high-risk change has merged, that the types sigfactory now writes for a Rails app hold while the app's own test suite runs, with sigtap, and close the change's runtime review. Use to work through the queue `runtime` of bin/queue, or before handing on a change that types method results or instance variables in booted apps.
---

# Check a merged change's types at run time

Work from the sigfactory root. Read [the repository instructions](../../../AGENTS.md). [sigtap](https://github.com/meganemura/sigtap)'s README has its options and its report form.

## What counts

sigtap runs a command with a TracePoint on every method a signature declares, and records each call whose arguments, result, or yielded values the signature does not hold. A review compares two runs of the same app and the same suite: the signatures sigfactory writes before the change (its parent on `main`) and after it (the merge commit). The verdict is the rows the second run has and the first does not.

| Row in `sigtap diff BASE NEW` | Meaning |
|---|---|
| new finding | the change wrote a type that a real call breaks: a hole the change made |
| gone finding | the change made a type `untyped` or exact where it was wrong before |
| `refuted: H_...` (with `--ivars`) | library code wrote a typed instance variable on an app object, which the hypothesis named says never happens |
| `modeled: ...` | such a write that sigfactory models; not a finding |

A finding that the base run also has is not the change's: rows of Ruby's own signatures (core RBS) appear on both sides and cancel. A review passes with 0 new findings and 0 new `refuted:` lines on every app.

## 0. Take the next change, and keep going

~~~sh
ruby bin/queue runtime next --claim --as NAME   # exits 3 when nothing is free
~~~

Then run steps 1 to 4 on that change. Claim it again to extend the hold past 60 minutes; a run on a large suite takes longer than that. When every app passes:

~~~sh
ruby bin/queue runtime done NUMBER --as NAME --note "sigtap 0 new on each app (BASE8 -> HEAD8)."
~~~

When an app shows a new finding, read it first (step 4). A real one goes to the change's author to fix forward on `main`; hand the item back with `ruby bin/queue runtime release NUMBER --as NAME --note "..."`, naming the method, the call site, and the shape that broke it, and leave the review open until the fix merges. Then take the next change.

## 1. Pick the two commits

The head is the change's merge commit on `main`; the base is its first parent. When several reviewed changes merged in a row, one run on the last merge against the parent of the first covers them all, and each item's note names that range.

Skip the run when `git diff --stat BASE HEAD -- lib` is empty: the signatures cannot differ, so the review passes with that note.

## 2. Write the signatures on both sides

For each app, in a copy of it per side, never in the app itself (`bin/worktree REF DIR` gives each ref its own checkout):

~~~sh
bundle exec ruby -I<checkout>/lib <checkout>/exe/sigfactory rbs
~~~

with `Sigfactory.types_from_bodies = true` in the copy's `config/sigfactory.rb`, and the switches the change's PR names turned on in both copies. Keep `.sigfactory/results.json` of each side: `bin/typediff BASE_RESULTS NEW_RESULTS` lists the slots the change gained, lost, or changed, which tells you where to look in step 4 and whether to add `--ivars`.

## 3. Run the suite under sigtap

~~~sh
bundle exec ruby -I<sigtap>/lib <sigtap>/exe/sigtap run --dir tap-SIDE -- bundle exec rspec   # or bin/rails test
bundle exec ruby -I<sigtap>/lib <sigtap>/exe/sigtap diff tap-BASE tap-NEW
~~~

- Add `--ivars` on both sides when the change types instance variables. It costs about ten times the run time, so a run on one side only is not a comparison.
- Run the base once per commit and keep its folder: every later review against that base reuses it.
- `--only NAMES` with the methods `bin/typediff --names` gave narrows the new side when the suite is slow. A narrowed run has no meaningful gone rows; count only new ones.

## 4. Read each new row before you call it a hole

1. Open the method's source and the call site the row names. Check the value's class against the written type, with `nil` and subclasses.
2. A row whose method the change did not touch (not in the typediff) is noise from test order or sampling: run that test file again on both sides before you report it.
3. A real hole goes into `test/probes/` as a case too (the [soundness hunt](../sigfactory-soundness-hunt/SKILL.md) has the form), so CI keeps it from coming back.

## Traps

- The app's Steepfile is the app's own. sigtap reads the one it finds in the copy: keep the Steepfile that names `sig/sigfactory/` and the app's own `sig/`, and put it back if another tool replaced it.
- A suite that needs a database needs the server running in the container, and its own database names per copy, so two copies never share one.
- A container that was reclaimed keeps `/tmp` but loses its processes: restart the database server, and run a long suite in the foreground in parts, since a background job dies with the turn.
- A literal with invalid UTF-8 bytes in the app's code once crashed `sigfactory rbs` on one side. A side that errors is not a pass: report the crash with its backtrace as a main-breaking fix.

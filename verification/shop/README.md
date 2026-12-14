# The shop fixture

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Call verdicts on the pipeline's signatures

[Call verdicts](call_verdicts.rb) runs at the end of `lean_smoke.sh`, on the
checked folder of the pipeline's output. It writes calls on the shop's
models, associations, concerns and tests into a copy of that folder, and
checks each call against the signatures the pipeline wrote. Each call is
accepted or refused, and the script holds each to the verdict it should get.

A call that does not get its verdict yet is a known hole, named in
[call_holes.txt](call_holes.txt). The run fails when a held verdict is lost,
when a hole closes and stays on the list, or when the number of holes
changes. Remove a hole from the list when a change closes it.

This check replaces the earlier shop chain, which inferred signatures from
traces and booted the shop to compare them. The pipeline writes those
signatures now, so the verdicts read what a user gets.

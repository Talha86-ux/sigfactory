# Verification plan

Read [the research goals](../docs/goals.md) for the destination and [the repository skill](../.agents/skills/railscan-lean-verification/SKILL.md) for the procedure.

## Current decision

Use the shop smoke run as the first handoff. It inventories the entire locked cache and generates contracts from the selected Rack and Rake entry points. The Rake argument projection connects an observed method, an emitted signature, and an independently replayable Lean certificate. Keep full application diagnostics available through the portable run.

## Next exit test

1. Reproduce the smoke run with the same verification sources, Ruby, Lean, and fixture lockfile.
2. Replay the generated argument-projection certificate. Check a deliberately invalid argument slot or stale input in a separate copy and record the rejection.
3. Share the emitted signature and its method identity, the Ruby and Steep observations, and the theorem and its premises. Record which facts are available for the next RBS or refactoring experiment.

After that handoff, use `coverage.json` and the portable diagnostics to choose a concrete missing contract. Keep absent, rejected, or unsupported entries visible, and update this plan when the new rule has an exit test. Put detailed results in [the experiment notes](README.md).

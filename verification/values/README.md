# Values

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Integer duration helpers

The portable checker reads the locked Active Support numeric extension,
duration arithmetic and time sources. The fixture bundle checks the active
definitions and replays `minute`, `minutes`, `hour`, and `hours`.
It checks elapsed seconds and the two `Duration#ago` result classes,
with both explicit references and the default `Time.current` with
and without a configured zone.

The generated signatures cover integer quantities and plain or zoned time
references. Lean checks the observed unit conversions and result cases.
Steep checks callers with both reference types and rejects a string
reference and an incorrect result type. The scope leaves calendar dates,
other duration units, and custom time-like objects unresolved.

# Values

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Integer duration helpers

The portable checker reads the locked Active Support numeric extension,
duration arithmetic and time sources. The fixture bundle checks the active
definitions and conformances `minute`, `minutes`, `hour`, and `hours`.
It checks elapsed seconds and the two `Duration#ago` result classes,
with both explicit references and the default `Time.current` with
and without a configured zone.

The generated signatures cover integer quantities and plain or zoned time
references. Lean checks the observed unit conversions and result cases.
Steep checks callers with both reference types and rejects a string
reference and an incorrect result type. The scope leaves calendar dates,
other duration units, and custom time-like objects unresolved.
`day` and `days` use the same constructor, at 86400 seconds.
Months and years stay unresolved: a calendar month is not a fixed length.

## Core extensions

`blank?` and `present?` return bool. The archived `Object#blank?` is false
for a value that does not answer `empty?`, and nil, false, and an empty
string or array are blank. A Postgres datetime is nil, a time, a zoned
time, or the float that infinity becomes, so a `blank?` guard drops nil
and keeps the float. The comparison after that guard stays unresolved.
`html_safe` returns `ActiveSupport::SafeBuffer`. A zero-argument
`to_sentence` returns a String. `Time.zone` stays untyped, because
`zone_default` is an open accessor.

`Duration#from_now` and `since` return a Time for a Time and a TimeWithZone for a TimeWithZone, like `ago`. `beginning_of_day` and `change` keep the receiver's class. `String#pluralize` returns a String, `Module#delegate` returns the Symbols it defined, and a TimeWithZone compares with a Time or a TimeWithZone through `<=>`. The conformance checks each on the locked Active Support.

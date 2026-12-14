# Values

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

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

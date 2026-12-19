# Presence of Active Record objects

A call reaching ActiveRecord::Core#present? returns true. A call reaching
ActiveRecord::Core#blank? returns false. Both reviewed bodies consist of a
single literal. They never ask whether the record was saved, and do not
read a column. The conformance allocates a record without a database and
checks the public owners, arities, files and returned values.

The signatures belong to the module. They say nothing about a different
implementation on a model, a singleton or a prepended module. An optional
record also needs the separate NilClass contract to narrow a guard.
Changing one reviewed body withdraws its shipped declaration independently.
The pair of observations is required for the verification page.

## What Lean proves

`RecordPresence.lean` models the two literal bodies.

- `present_is_true`, `blank_is_false`, and `opposite`: for every app and every record, `present?` gives true and `blank?` gives false, whatever the record holds.
- `agrees_sound`: the checker that `certify` asks about one run holds what the two calls gave to the bodies, and the written returns to the types `true` and `false`.

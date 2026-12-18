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

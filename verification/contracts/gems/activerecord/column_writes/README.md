# Column writes

What a record's column writer changes: `story.title = "x"` between `return unless domain` and a read of `domain`.

## What it gives

- A column writer that Active Record generates is a def with one statement, `_write_attribute(name, value)`. `_write_attribute` writes the record's attribute set at that one name (`write_from_user`), after the readonly check raises for a readonly column of a saved record.
- The reader of an association is a def that calls the association's `reader`. A singular association's reader loads the target again when it is stale, and a `belongs_to` is stale exactly when the value of its key column differs from the one it had when it loaded.
- So a column write changes the column's reader, and the reader of each `belongs_to` whose key is that column, and no other reader of the record.

## What the gem ships

The contract writes no signature. It ships as a contract that `writes` through `ActiveRecord::AttributeMethods::Write#_write_attribute`: its premises are the eight methods below, and only where the app holds the reviewed bodies of all of them does `sigfactory check` take a column writer as a change of the column, its aliases, the `belongs_to` keyed by it, and each other singular association, in place of a change of the whole record. The other singular associations are there because a `has_one` can read through a `belongs_to` of the record, which the facts do not say. A writer that the app's own files define, and every writer of a model that defines `_write_attribute`, changes the whole record as before.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record and Active Model: the def that `define_method_attribute=` writes, `_write_attribute` and its readonly check, `write_from_user`, the reader that `define_readers` writes, `SingularAssociation#reader`, `Association#stale_target?`, and `BelongsToAssociation#stale_state`.
- `column_writes_conformance.rb` runs on the bundle's own Active Record, on tables of its own in memory. It loads a `belongs_to`, writes another column, and sees the column's new value, the other columns as they were, and the same target with no query. Then it writes the key, and sees the new target, and nil for a nil key.

## What it assumes

- No file of the app defines the column writer, `_write_attribute`, or the `belongs_to` reader again, and no module the app or a gem puts in front of Active Record's does.
- The reader of a `has_one` is taken as changed by every column writer.

The contract has no Lean model: it gives no type, only which readers a write can change, and the conformance sees those readers.

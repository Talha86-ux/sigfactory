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

## What Lean proves

`ColumnWrites.lean` models the bodies the contract stands on: a column writer writes the record's attribute set at its one name, and a belongs_to reader gives its loaded target unless the key it was loaded with differs from the key the record holds, and else loads the row of that key.

- `column_reads_its_write` and `other_column_kept`: for every app, after a write the written column's reader gives the value written, and every other column's reader gives what it gave.
- `unkeyed_belongs_to_kept`: a belongs_to whose key is another column gives what it gave.
- `keyed_belongs_to_reads_the_new_key`: a belongs_to keyed by the written column gives the row of the new key, loaded or not, where each loaded target is the row of the key it was loaded with.
- `agrees_sound`: the checker that `certify` asks about one run holds what the conformance saw after each write to the model.

The contract gives no type, only which readers a write can change.

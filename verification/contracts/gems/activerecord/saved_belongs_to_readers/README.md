# Saved belongs_to readers

The reader of a belongs_to whose key is NOT NULL and has a foreign key to the target's table, on a record that the database holds.

## What it says

It writes no signature. The reader is written with nil, as `::Target?`, because a record from `new` gives nil, and that stays so.

For each belongs_to that the stages before wrote as `::Target?`: where the key column is NOT NULL, the schema has a foreign key from that column to the target's table, the association has no scope, and a booted copy of the application saw no default scope on the target, the contract says that a saved record gives the target (`page.when_saved`), with the key as the reason, such as `slips.holder_id is NOT NULL and has a foreign key to holders`.
The pipeline writes the saved world from that and lists apart the errors that only the kept nil gives ("The saved world" in [the layout](../../../README.md)).

It leaves out:

- a key that may hold NULL;
- a key with no foreign key, or with one that points at another table;
- a foreign key that names another primary key than `id`, that is not validated, or that is deferred, and one with an option the schema reader does not know;
- an association with a scope, and one that the stages did not write as the target or nil, such as a polymorphic one or one with a class name;
- a target with a default scope, and a target that no booted copy of the application looked at, as in a run with no copy;
- every reader when its conformance did not run, ran on other files, or saw other guards.

Its report, `readers`, lists each reader it named.

The facts come from two shared readers:

- The schema reader (`readers/schema.rb`) puts `references` on a column that a foreign key of `schema.rb` is on: `add_foreign_key` and `t.foreign_key` in a table's block. With no `column:`, the column is the singular of the target table under the conventional inflection the reader assumes for every table.
- The booted copy (`models/writer_conformance.rb`) says `default_scoped` for each model: a default scope that Active Record would add to a query, from the class, a concern, a parent class, or a gem, or a `default_scope` class method of the application's. The text of the model cannot say there is none.

## What it stands on

- The marker lines of the reader: `SingularAssociation#reader` reloads a target that is not loaded, `Association#reload` and `#load_target` run `find_target` when `BelongsToAssociation#find_target?` holds, which needs the key present (`#foreign_key_present?`), `SingularAssociation#find_target` takes the first record of the scope, and `Association#scope` and `#target_scope` make that scope from the target class's scope for associations and the association's own.
- `saved_belongs_to_readers_conformance.rb` runs in the bundle the conformances share, on tables of its own in memory with a NOT NULL key and a foreign key. It sees that a record from `new` gives nil, that the database refuses a row with no key, a key that names no row, and the delete of a row that a key points at, and that a saved record and a loaded one give the target, with `optional: true` too. It also sees that a default scope on the target can hide it from a loaded record. It hands over the guards for which that held.

## Why it is right

The key of a saved record holds a value, since the column is NOT NULL, and the foreign key makes the database hold a row of the target's table with that id for as long as the record points at it. The reader looks the target up by that id with no condition but the target's default scope, which the contract asks to be none, so it finds the row. The test of [the saved world](../../../saved_world_test.rb) holds, for drawn signatures and readers, that only a named reader changes.

## What Lean proves

`SavedBelongsToReaders.lean` models the reader as a lookup of the key in the rows of the target that the scope keeps.

- `saved_reader_finds_the_target`: for every app, a key that names a row of the target, under a scope that keeps every row, gives a row and not nil, which the NOT NULL column and the foreign key make true of a saved record.
- `unsaved_key_gives_nil`: a key that is not there yet gives nil, which is why the written reader keeps its nil.
- `a_default_scope_can_hide_it`: a scope that drops the row gives nil, which is why the contract asks for a target with no default scope.
- `agrees_sound`: the checker that `certify` asks about one run holds that the conformance saw both guards, and that each reader written for a saved record is its written type less nil.

## What it assumes

- No row of the target is deleted between the load of the record and the read. The foreign key refuses the delete while the row is in the database, and a loaded target is kept.
- The code does not assign nil to the reader or to the key of a saved record.
- The reader runs on a record that the database holds. A callback before the first save, and code on a record from `new`, can see the nil. The second text of the pipeline gives a record from `new`, and self in the code before the write, a type that keeps the nil, so those errors stay in the first group ("The saved world" in [the layout](../../../README.md)).
- The foreign key is checked by the database for every row.

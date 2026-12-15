# Saved column readers

The reader of a NOT NULL column, on a record that the database holds.

## What it says

It writes no signature. The reader of a column is written with nil, because a record from `new` gives nil, and that stays so.

For each model, each NOT NULL column of the kinds integer, bigint, string, text, boolean, and datetime: the contract says that a saved record gives a value (`page.when_saved`), with the column as the reason, such as `parcels.label is NOT NULL`. The pipeline writes the saved world from that and lists apart the errors that only the kept nil gives ("The saved world" in [the layout](../../../README.md)).

It leaves out:

- a column that may hold NULL;
- a column the model normalizes, and one with a codec other than the datetime one: the model then puts code of its own between the stored value and the reader;
- a column of another kind, and one that the stages before wrote with another type than its kind's, such as a typed id;
- a kind whose reader its conformance did not see give a value;
- the datetime columns, where the lines of the datetime codec do not stand on the lock.

Its report, `columns` and `kinds`, lists each column it named and the kinds that stood.

## What it stands on

- The marker lines of Active Model's read of a stored value: `Attribute::FromDatabase#type_cast`, `Type::Value#deserialize` and `#cast`, and the casts of the integer, string, and boolean types. Each gives nil only for a stored nil, or for a stored value that the type itself never writes (a blank string for an integer, an empty string for a boolean).
- For datetime, as a part: `Type::DateTime#cast_value` and the time zone converter's `deserialize`, which give nil only for nil, an empty string, or a string that reads as no time.
- `saved_column_readers_conformance.rb` runs in the bundle the conformances share, on a table of its own in memory with a NOT NULL column of each kind. It sees that a record from `new` gives nil, that the database refuses a row with no value, and that a saved record and a loaded one give a value of the kind's class, also for 0, an empty string, and false. It hands over the kinds for which that held.
- The contract says nothing when the conformance did not run, ran on other files, or when a marker line does not stand.

## Why it is right

A NOT NULL column holds no NULL in a row of the database, and the lines above give a value for every stored value that the column's own type writes. The test of [the saved world](../../../saved_world_test.rb) holds, for drawn signatures and readers, that only a named reader changes.

[SavedColumnReaders.lean](SavedColumnReaders.lean) is one record across build, assignment, a refused save, a successful save, reload, and destroy. The id is absent until a save succeeds, and destroy keeps it, so one reader type for every phase is the optional one. A column is absent until it is assigned, which can be before the row exists. A missing required owner is a validation that writes no row; a row with NULL in a NOT NULL column is a different refusal, from the database. `named_gives_a_value_once_saved` proves that a NOT NULL, plain column of a seen kind gives a value in every phase after a save.

The conformance runs those phases on a record with a required owner, on tables of its own. `certify` holds each named column to the rule in Lean (`allNamed`), and checks that the signatures still write its reader with nil.

## What it assumes

- Each stored value is one that the column's own type wrote. A row that other SQL wrote can hold a value that the type reads as nil.
- The code does not assign nil to the attribute of a saved record.
- The reader runs on a record that the database holds. A callback before the first save, and code on a record from `new`, can see the nil. The second text of the pipeline gives a record from `new`, and self in the code before the write, a type that keeps the nil, so those errors stay in the first group ("The saved world" in [the layout](../../../README.md)).

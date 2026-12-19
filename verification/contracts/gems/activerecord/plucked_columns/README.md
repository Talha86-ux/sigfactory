# Plucked columns

pluck of a NOT NULL column, on the class and on a relation.

## What it says

For each model, each NOT NULL column that [saved column readers](../saved_column_readers/README.md) speaks of (integer, bigint, string, text, boolean, and, as a part, datetime; no normalization and no other codec), whose pluck the stages before wrote with the column's own type: the element of a pluck of the column has no nil.
It puts that type on the model's sheet as `stored`, and [column plucks](../column_plucks/README.md) writes it into the pluck of the class, of a relation, and of a relation after a left join.

It leaves the nil in:

- the pluck of a collection, such as `order.line_items.pluck(:sku)`: a loaded collection maps its records, and a record built on it and not saved gives nil;
- the reader of the column, and `[]`: a record from `new` gives nil;
- a column that may hold NULL, one the model normalizes or decodes, one of another kind, and one whose pluck a stage before wrote with another type;
- a kind whose pluck its conformance did not see give a value;
- the datetime columns, where the lines of the datetime codec do not stand on the lock.

Its report, `columns` and `kinds`, lists each column it typed and the kinds that stood.

## What it stands on

- `Calculations#pluck`: on a loaded relation it maps the loaded records; otherwise it reads the rows and casts them (`type_cast_pluck_values`), with the type of each column's attribute, through `Result#cast_values`, which deserializes each value with that type.
- The marker lines of Active Model's deserializers, as saved column readers stands on them: each gives nil only for a stored nil, or for a stored value that the type itself never writes.
- `plucked_columns_conformance.rb` runs in the bundle the conformances share, on tables of its own in memory with a NOT NULL column of each kind. It plucks each column through the class, a where, a loaded relation, and with a second column, for rows that hold 0, an empty string, and false too, and sees a value of the kind's class each time. It also sees that a collection with a record built on it gives nil for that record. It hands over the kinds for which the values held.

## Why it is right

A NOT NULL column holds no NULL in a row of the database. pluck on the class or a relation reads the rows of the table, unless the relation is loaded, and a relation of the class is loaded only from the table. The deserializers give a value for every stored value that the column's own type writes.

## What Lean proves

`PluckedColumns.lean` models the deserializers and the rows pluck reads: a stored nil reads as nil, Integer and Boolean read a blank or empty value as nil, a datetime reads through its codec, and a record built on a collection and not saved reads as nil.

- `deserialize_of_written_is_a_value`: for every app, each kind reads a value from every stored value its own type writes.
- `pluck_of_stored_rows_gives_values`: so pluck of stored rows, as on the class or a relation, gives a value for each element.
- `a_built_record_gives_nil`: a record built on a collection gives nil, which is why the pluck of a collection keeps the nil.
- `boolean_reads_empty_as_nil`: a value no type writes can read as nil, which is why the contract assumes the stored values are the type's own.
- `agrees_sound`: the checker that `certify` asks about one run holds the kinds the conformance saw to every kind the model knows, and each column the run typed to a kind it saw.

## What it assumes

- Each stored value is one that the column's own type wrote. A row that other SQL wrote can hold a value that the type reads as nil.
- The code does not assign nil to a column of a record in a loaded relation before it plucks the relation.

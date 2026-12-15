# Order columns

`order` on a model, its relation, and its collection takes the model's columns as Symbols, a hash of columns to `:asc` or `:desc`, an `Arel.sql` literal, or a plain String that names a column alone or with `ASC`, `DESC`, `asc`, or `desc`, and gives the relation. `last` gives a record or `nil`, and `last(n)` an Array of records in the relation's order.

## What it stands on

- `activerecord`: the model's `order` is the relation's (`delegate(*QUERYING_METHODS, to: :all)`), `QueryMethods#order` spawns a new relation, `FinderMethods#last` and `CollectionProxy#last` give a record or the last n records, and `Arel.sql` gives a `SqlLiteral`, a String, with no binds and keeps one it is handed.
- `order_columns_conformance.rb` runs order and last on a model, a relation, and a has_many collection whose scope orders it, on tables of its own in memory: both directions, a loaded and a limited relation, an empty one, a count of zero and `nil`, a direction Rails refuses, `Arel.sql` with and without binds, and plain Strings, one of which Rails refuses. It compares `last` and `Arel.sql` with the cases `OrderColumns.lean` prints.

## Boundary

- Runs at `model_members` and writes to the `:order` and `:last` slots of each sheet: the class (unless the model defines `order` or `last` on its class, and `order` only for a model with typed columns), the relation, and the collection. It says `order_columns` on each sheet, which the named scope and concern contracts read from the model's report row.
- The `Arel.sql` declaration goes in `after_sheets`, and the stage writes it once after the sheets.
- A plain String other than a column with a direction, such as a table prefix, stays refused, and so does an adapter's own expression.
- The Symbol and hash forms of `order` on the relation stand on no line and are written on every lock. Everything else stands on the part `finders`: where one of its files does not stand on the lock, the class, the collection, `last`, the literal and the plain Strings, and `Arel.sql` are not written.
- `OrderColumns.lean` models `last` (`selectLast`) and `Arel.sql` (`arelSql`), and its checkers hold the written overloads to the forms: `orderShape` and `counted` once a declaration, `columnsWritten` over every column, and `lastShape`.

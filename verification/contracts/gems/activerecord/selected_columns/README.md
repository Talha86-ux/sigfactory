# Selected columns

select and reselect with the model's own columns, on the class, a relation, and a collection.

## What it says

For each model, on its class and on its relation (`_Query`):

- `select(:a, :b)`, where each name is one of the model's columns, gives the model's relation;
- `select { |record| ... }`, with no field, gives an Array of the model's records;
- `reselect(:a, :b)` gives the model's relation.

On its collection (`_Rows`) it writes the same `select`. The relation keeps the extensions of a scope and of an association, so the interfaces of a scope with a block and of an association collection give their own relation from `select` and `reselect`, as from `where`. The collection keeps its `reselect` untyped, as the model query stage writes it.
Every other form (a String, a Hash, an Arel node, a name that is not a column) keeps an untyped arm.
It writes nothing on the class of a model whose body defines `select` or `reselect`.

Its report, `models`, lists each model with the columns it typed and whether it wrote on the class.

## The hole it leaves

The records of `select(:a, :b)` are still the model's records, and the type says so.
A reader of a column that was not selected raises `ActiveModel::MissingAttributeError`, and the type does not refuse that call: `Parcel.select(:label).first.weight` type checks.
A type that names only the selected readers would close the hole. It is not written now: no target showed such a bug.

## What it stands on

- `QueryMethods#select`: with a block and no field it returns `super()`, the Enumerable's `select` over the records; with fields it spawns a relation and adds them (`_select!`). With a block and a field, or with neither, it raises.
- `QueryMethods#reselect`: it spawns a relation and replaces the selected fields (`reselect!`).
- The class hands `select` and `reselect` to `all`. A collection proxy does not hand `select` to its scope, so the method of the relation runs on the proxy itself, and the block form reads the loaded records, a record built and not saved too.
- `selected_columns_conformance.rb` runs in the bundle the conformances share, on tables of its own in memory. It selects with columns through the class, a where, and a collection, and sees a relation of the model whose records are the model's. It sees the relation keep the methods of a scope's block and of an association's block. It selects with a block on the class, a relation, and a collection with a built record, and sees an Array of the model's records. It sees a block with a field, and no argument, raise. It also sees the hole: a reader of a column that was not selected raises. It hands over the forms that held, and the contract writes only when all of them did.

## Why it is right

`SelectedColumns.lean` models what `select` and `reselect` do with fields and a block, and proves that fields give a relation and a block gives an Array.
Its checker holds each written declaration to an arm that takes the model's columns and gives its relation, and for `select` to an arm that takes a block of one record and gives an Array of records.
It proves that an accepted `select` has the arm of the relation, and that a `select` without the arm of the columns is refused.

## What it assumes

- The model's class body does not define `select` or `reselect`, and no module it extends does.
- A record of a relation that selected some columns raises `ActiveModel::MissingAttributeError` on a reader of another column: the type does not refuse that call.

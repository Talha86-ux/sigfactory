# Relation batches

`find_each`, `find_in_batches`, and `in_batches` on a model, its relation, and its collection.

## What it writes

It is a contract of the model queries ([the form](../../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts members on the sheet of each model, and the model query stage writes the sheets.

For each model, its relation (`_Query`), its collection (`_Rows`), and the model's own object get

```rbs
def find_each: (?start: untyped, ?finish: untyped, ?batch_size: untyped, ?error_on_ignore: untyped, ?cursor: untyped, ?order: untyped) { (::Parcel) -> void } -> nil
             | (?start: untyped, ?finish: untyped, ?batch_size: untyped, ?error_on_ignore: untyped, ?cursor: untyped, ?order: untyped) -> ::Enumerator[::Parcel, nil]
def find_in_batches: (...same options...) { (::Array[::Parcel]) -> void } -> nil
                   | (...same options...) -> ::Enumerator[::Array[::Parcel], nil]
```

So a block that takes the record for another type is refused, and the result of a call with a block is nil, not the records.

The gem ships the same types (`lib/sigfactory/contracts.json`). The relation class and the collection class that Active Record makes for each model answer with the defs of `ActiveRecord::Batches`, so their members name that module in `answered_by`, and the gem checks the premise on the module's body. The model's own object answers with the `delegate` line of `ActiveRecord::Querying`, which hands the call to `all`.

The gem alone also gets `in_batches` on the same three: with a block it yields each batch as a relation of the model, `::Parcel::ActiveRecord_Relation`, and returns nil (a collection yields the model's association relation, a class sigfactory does not write, so the block there takes `untyped`); without one it returns `::ActiveRecord::Batches::BatchEnumerator`, which takes `delete_all` and the rest on each batch. The sheets of the pipeline name no relation class to yield, so this contract puts no `in_batches` on them. Where no signature the app reads declares `ActiveRecord::Batches::BatchEnumerator`, as in an app with no RBS collection, the gem leaves the method to Active Record's own untyped one and says why.

Its report, `models`, lists each model with whether it has a collection.

## What it stands on

- Lines of the locked Active Record: `find_each` iterates each batch's records, `find_in_batches` yields each batch as an array, `in_batches` returns a `BatchEnumerator` without a block and picks the loaded or the unloaded walk with one, and both walks yield and return nil. `all` on a model gives its default scoped relation.
- Lines of the locked Active Support that make a `delegate` line into a method.
- `relation_batches_conformance.rb` runs in the bundle the conformances share, with tables of its own in memory. It checks the files the methods come from, then runs both methods on a relation, a loaded relation, a `has_many` collection, a model, and an empty relation: with a block each yields the records, or arrays of them, and returns nil; without a block each gives an enumerator of the same. It runs `in_batches` on the first four: with a block each batch is a relation of the class Active Record makes for the model, or of its association relation class on the collection, and the result is nil, and without one the result is a `BatchEnumerator` over the same batches.
- The contract puts nothing on a sheet when the conformance did not run, ran on other files, or when a line does not stand.

## Why it is right

[`RelationBatches.lean`](RelationBatches.lean) says what a batch walk gives: the records, one by one or as arrays, to the block and nil as the result, and without a block an enumerator of what the block would take. It says nothing of `in_batches`, which the sheets do not hold; the conformance is what holds the gem's type of it. It proves a checker: the written overloads pass only when they are the block form that takes that and returns nil, then the form with no block that gives the enumerator, with keyword options alone.
`certify` reads the overloads of both methods on each model's relation, and on its collection where it has one, from the written signatures, and Lean decides the check.
`examples` shows the rows of a model in use: with a block the result is nil, without one the enumerator, and a block that takes the record for an integer is refused.

## What it assumes

- A model's relation class, its collection class, and its own object answer `find_each`, `find_in_batches`, and `in_batches` with Active Record's own defs. The gem withholds the type where the app holds another.

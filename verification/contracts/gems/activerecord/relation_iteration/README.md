# Relation iteration

`each` on a model's relation, on a query through its collection (its association relation), and on its collection.

## What it writes

It is a contract of the model queries ([the form](../../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts members on the sheet of each model, and the model query stage writes the sheets.

For each model, its relation (`_Query`) and its collection (`_Rows`) get

```rbs
def each: () { (::Parcel) -> void } -> ::Array[::Parcel]
        | () -> ::Enumerator[::Parcel, ::Array[::Parcel]]
```

So a block that takes the record for another type is refused.

Its report, `models`, lists each model with whether it has a collection.

## What it stands on

- Lines of the locked Active Record: the delegation of `each` to `records` on a relation, a relation's `records`, the association relation's `exec_queries`, which gives what the relation's gives, and a collection's `records`, which loads the target.
- `relation_iteration_conformance.rb` runs in the bundle the conformances share, with tables of its own in memory. It checks that `each` is the delegation of the locked file, then iterates a relation, an empty relation, a `has_many` collection, and a query through it: each yields its records to a block and returns the same records, gives an enumerator of them without a block, and refuses an argument.
- The contract puts nothing on a sheet when the conformance did not run, ran on other files, or when a line does not stand.

## Why it is right

[`RelationIteration.lean`](RelationIteration.lean) says what iteration gives: with a block, the records yielded and the same records returned; without one, an enumerator of them. It proves a checker: the written overloads of `each` pass only when they are the block form that takes the model's record and returns the array of them, then the form with no block that gives the enumerator of them.
`certify` reads the overloads of `each` on each model's relation, and on its collection where it has one, from the written signatures, and Lean decides the check.
`examples` shows the rows of a model in use: with a block they are the array of its records, without one the enumerator, and a block that takes the record for an integer is refused.

## What it assumes

- Ordinary Active Record relation delegation and record loading.

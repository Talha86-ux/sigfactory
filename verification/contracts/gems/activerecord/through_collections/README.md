# Through collections

The relations of a `has_many` through ([through associations](../through_associations/README.md)).

## What it writes

It runs at the place `model_sheets`, after the [extended collections](../extended_collections/README.md), where the model queries wrote the interfaces of every model and no other stage read them yet. For each through association whose target has a query interface:

- `interface ::Account::_ItemsThrough` again, with the members of the target's rows (`::Item::_Rows`) but `create!`, where `where` and `order` give `::Account::_ItemsThroughQuery`, `where` with no argument gives `::Account::_ItemsThroughWhereChain`, and `first!` gives the target.
- `interface ::Account::_ItemsThroughQuery`, with the members of the target's query but `destroy_all`, where `where`, `order`, `limit`, and `includes` give the query, and `delete_all` gives the count it deleted.
- `interface ::Account::_ItemsThroughWhereChain`, with the target's where-chain, where `not` gives the query.

Its report, `refined`, lists the collections it wrote, with `refined: true`. The library surface and its probe read them.

## What it stands on

Nothing of its own. What the relations do is what the conformance of the through association contract saw: `create!` raises and writes nothing, and `delete_all` on a query deletes the rows it selects.

## Why it is right

[ThroughCollections.lean](ThroughCollections.lean) decides that the shape of each written collection is the one of its roles put in place: on the collection and on its query, `first!` gives the target and `where` gives the query or the where-chain; `not` gives the query; `delete_all` gives a count; and neither has `create!` or `destroy_all`. It is no theorem about the application's names. `certify` gives Lean each overload as RBS prints it, with the whole name of the target, of the query, and of the where-chain each put as one letter (`T`, `Q`, `C`). One place does that (`ThroughCollections.roles`): one letter a role, and it stops the certificate when two roles share a name or a line already holds one of the letters as a name. A line that names another model keeps that name as it is written, so Lean refuses it (`test_another_models_query_on_a_long_name_is_refused`).

The letters are there for time: the kernel compares a name one character at a time. With the names as written, a collection whose owner has a name of 100 characters took about 1.5 seconds; with the letters, the test of 60 collections and one such name takes about 16 seconds, about 0.26 seconds a collection.

`examples` shows that `first!` and a filtered chain give the target, that `delete_all` gives a count, and that `create!` and `destroy_all` are refused.

## What it assumes

- `create!` on the collection raises and writes nothing, and `delete_all` on a query deletes the rows it selects, as the conformance of the through association contract saw.
- The model query stage gives the target's rows, query, and where-chain interfaces.

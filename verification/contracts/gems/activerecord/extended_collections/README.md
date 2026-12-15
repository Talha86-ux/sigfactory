# Extended collections

The relations of a `has_many` collection that a module extends ([association extensions](../association_extensions/README.md)).

## What it writes

It runs at the place `model_sheets`, where the model queries wrote the interfaces of every model and no stage read them yet. For each collection the association extension contract wrote, whose target has a query interface:

- `interface ::Crate::_Parcels` again, with the members of the target's rows (`::Parcel::_Rows`), where `where` and `order` give `(::Crate::_ParcelsQuery & ::ParcelListing)` and `where` with no argument gives `::Crate::_ParcelsWhereChain`.
- `interface ::Crate::_ParcelsQuery`, with the members of the target's query, where `where`, `order`, `limit`, `includes`, `select`, and `reselect` give the extended relation.
- `interface ::Crate::_ParcelsWhereChain`, with the target's where-chain, where `not` gives the extended relation.
- For a block, the note `# @implements ::Crate::ParcelsAssociationExtension` on its `has_many ... do` line, so the checker reads the block's method with the collection as its self.

Its report, `refined`, lists the collections it wrote, with `refined: true`. The library surface and its probe read them.

## What it stands on

Nothing of its own. The relation steps that keep the module are what the conformance of the association extension contract saw: the module answers after `where`, after `where.not`, and after `order`, `limit`, and `includes`.

## Why it is right

[ExtendedCollections.lean](ExtendedCollections.lean) holds what one written collection says: `create!` and `pluck` are the target's; `where` on the collection and on its query gives the extended relation, or the where-chain with no argument; `not` gives the extended relation; and each other step of the query does too. `certify` decides that for each collection, and states with the model of the association extension contract (`certifies_with "association_extensions"`) that an ordinary step keeps the module. For a block it decides that some overload of `sum` on the target's query takes the block's column and gives what the block's method is declared to give, and states with the model of the [money](../money/README.md) contract that a SQL sum decodes to an amount and that `none` gives another value.

`examples` shows that the module's method answers on the collection, after `where`, and after `where.not` and the steps that follow; that `create!` gives the target; and that the method is refused on a query of the target that starts elsewhere.

## What it assumes

- The relation steps keep the modules that extend the collection, as the association extension contract's conformance saw.
- The model query stage gives the target's rows, query, and where-chain interfaces.

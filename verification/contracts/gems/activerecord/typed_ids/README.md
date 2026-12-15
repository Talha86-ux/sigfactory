# Typed ids

An identifier class per table, as the application's own codec `TypedId` defines it.

## What it says

A model that says `Id = Class.new(TypedId)` and `attribute :id, Id.type` reads its id as `::Model::Id?`.
A model that reads a foreign key with another model's class, `attribute :owner_id, Owner::Id.type`, reads that column as `::Owner::Id?`.
Each such column takes the identifier, a number, or a digit string as input (`input_type`), which the model queries read for `create!`, `where`, and `find_by`.
A `has_many` of a model whose target's id is an identifier gets its id reader, `owner.item_ids`, as `::Array[::Item::Id?]`: a loaded collection can hold a record that is not saved, whose id is nil.

The contract declares the codec, each identifier class, and the id readers.
It also declares `attribute` on `ActiveRecord::Base`, which the money columns read too: whichever of the two writes first writes it.

It runs before the schema render, after `scanned`.
The scan leaves a column that the class body reads with `attribute` ("explicit model definition"), and the contract gives it the identifier.

It leaves out:

- a column that the class body names in another call too (`enum`, `serialize`, `store`, ...), or whose reader or writer it defines;
- a column that is not an integer;
- an application whose `app/models/typed_id.rb` is not the codec its conformance ran, or that declares `TypedId` in another file too.

Its report lists the `fields`, the identifier `classes`, and the id `readers`.

## What it stands on

- `ActiveModel::AttributeRegistration::ClassMethods#attribute` registers the type that the class body gives, and resolves a Symbol to a registered type.
- `ActiveRecord::Associations::CollectionAssociation#ids_reader` plucks the association's primary key from the records in memory, or from the scope.
- `typed_ids_conformance.rb` runs the application's codec in the bundle the conformances share, on tables of its own in memory. It sees a record's id and a foreign key decode to the identifier of their own tables, a number and a digit string cast to it, an identifier of another table refused, where and find_by take it, and a collection's id reader give the identifiers with nil for a record that is not saved. It hands over what it saw and the digest of the codec it ran, and the contract writes only when that is the digest of the application's `app/models/typed_id.rb`.

## Why it is right

`TypedIds.lean` models the codec: a cast to the identifier of the column's own table, the refusal of another table's, the number it writes, and a loaded list that keeps nil.
The certificate states these for the classes and the numbers that the conformance saw, and holds each written reader and identifier class to the report.
The queries that take the identifier are probed at the end of the model queries ([`typed_id_queries.rb`](../../../../queries/typed_id_queries.rb)), which this contract runs too early to see.

## What it assumes

- The identifier codec source matches the checked implementation.
- Integer storage and conventional association primary keys.
- Constructed identifier values use integer payloads.
- No later attribute or association override.

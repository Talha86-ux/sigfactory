# Association extensions

A `has_many` collection that a module extends: by `extend: SomeModule`, or by a block of one method.

## What it writes

It is a contract before the schema render ([the form](../../../README.md#a-contract-before-the-schema-render)), after `postgres_timestamps`: a block reads the codec of a money column, which the column contracts give first. It types the reader of each such association that the scan left (`gives`), and the render writes it.

- A `has_many` with `extend: ParcelListing`, no block, and at most an ordering scope, where `ParcelListing` is a module that one file of the application's models or lib defines once, at the top of the file, with methods that each take nothing and return one literal, none of them a method of a relation or a collection proxy. The reader gives `(::Crate::_Parcels & ::ParcelListing)`, and the contract declares `module ::ParcelListing` with each method and the literal's type.
- A `has_many :parcels do ... end` with no other argument, whose block defines one method `where(enum: "value").sum(:column)` of the target, where the column holds money and the enum has the value. Rails puts the block in the module `Crate::ParcelsAssociationExtension`. The reader gives `(::Crate::_Parcels & ::Crate::ParcelsAssociationExtension)`, and the contract declares the module, with the collection as its self, and the method as `() -> (::Money | 0)`.
- For each one, `interface ::Crate::_Parcels` with the target's rows. The contract of [extended collections](../extended_collections/README.md) writes it again once the model queries wrote the target's interfaces.

Its report gives the rows: `named` and `blocks`, each with the owner, the association, the module, the collection's interface, the target, the line, and the module's methods.

## What it stands on

The lines of Active Record that make the module of a block a constant of the owner (`Builder::CollectionAssociation.define_extensions`), that keep `extend:` on the reflection, and that extend the association's scope and the collection proxy with them.

`association_extensions_conformance.rb` runs in the bundle the conformances share, on tables of its own in memory. It extends a collection with a named module and another with a block that sums a column of a value type of its own over one value of an enum. It sees the module answer on the collection, after `where`, after `where.not`, and after the steps that follow, and not on an unrelated query or on the loaded Array. It sees the block's module named on the owner, the sum decoded by the column's type on rows and on an empty collection, and the plain 0 of `none`. It hands the contract the methods of a relation and a collection proxy, which a module's method must not take.

## Why it is right

[AssociationExtensions.lean](AssociationExtensions.lean) models a relation with the modules that extend it: attaching one keeps the model, an ordinary step keeps the modules, a query that starts elsewhere has none, and an Array carries none. `certify` holds each written reader to the collection and the module, and each method of the module to the type the rule found. The [extended collections](../extended_collections/README.md) certificate holds a block's sum to the target's query, with the money model.

[Scopes.lean](Scopes.lean) models the fallback of an association's scope after a callback.

`examples` shows that the reader's method has its type, a wrong type is refused, and the module's method has it too.

## What it assumes

- No other code redefines the module's methods or extends the collection again.
- The application's money type sums to itself, and to 0 on a relation that holds no row (the money stage).

# Predicates

A one-line method of a model that asks about the items of one of its `has_many` associations by a foreign key: `parcels.any? { |parcel| parcel.stamp_id == stamp.id }`, or `parcels.find { |parcel| parcel.stamp_id == stamp.id }&.label`.

## What it writes

- For each such method: `def name: (::Target) -> bool` for `any?`, and `def name: (::Target) -> T` for `find` and a safe read of a column of type `T`, which must allow nil. `Target` is the class of the one `belongs_to` of the item whose foreign key the block compares.
- The methods of one model go in one `class ::Owner` block.
- A method is typed only when it is public, defined once in its class body, takes one required parameter, and its body is the one call, with a block of one parameter that compares the item's foreign key with the `id` of the method's parameter. The foreign key column and the target's `id` column must have the same type.

Its report, `rows`, lists each method it typed, an empty list too: the probes of the chain read it.

## What it stands on

- No gem: the rule reads the shape of the application's own code and the models that the model stage reported (columns and associations).
- No conformance runs it, and it stands on no line of a gem.

## Why it is right

No Lean model is about this rule, so the contract has no `certify`. `examples` shows that the checker takes the record of the key and refuses nil in its place, for each method it typed.

## What it assumes

- The item's foreign key column and the target's `id` column hold values of the one type that the schema gives both.
- A foreign-key comparison gives a candidate parameter class, not the one class that a caller passes at run time: another object may also answer `id`.

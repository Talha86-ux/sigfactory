# Models

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Required associations

[Association.lean](../lean/Association.lean) models a fresh lookup in one snapshot.
For a key matching the stored key, a result exists exactly when the key is
present, its target exists and the target passes the scope. The theorem
covers a single ordinary lookup. Caching, custom readers, concurrent changes
and translation from Rails metadata are outside the model.

The shop conformance parses the committed Order signature and checks concrete
values with RBS::Test. A customer passes and a missing optional coupon passes.
An order that has not been saved has no customer, and saving it without one
is refused, so `optional: false` does not make the reader present. `customer_id`
is NOT NULL and still holds the id after the customer row is deleted, while
`coupon_id` may be null. In both cases a fresh find reads nil.
Assigning nil leaves the order persisted. Reload restores the customer.
A restricted association hides the existing customer. Deleting the target
leaves the cached association populated, but a fresh find on the unchanged
order returns nil for customer even though customer_id is present. The shop
has no foreign key constraint on that column.

A required `belongs_to` reads as its record or nil. `optional:` records
whether the foreign key may be null, and the reader does not follow it:
the target row can be gone, a scope can hide it, and an assignment of nil
returns nil before the record is saved. `Order#customer` is
`() -> ::Customer?`. The conformance accepts a customer and nil, and rejects
an order.

## Record state

[RecordState.lean](../lean/RecordState.lean) is one reader across build,
assignment, a refused save, a successful save, reload, and destroy. `id`
is absent until a save succeeds, and destroy leaves it. `customer_id` is
absent until it is assigned, which can be before the row exists. `status`
is the enum default, so it is present in every one of those phases. That
is not what NOT NULL says.

A refused save is the validation `Customer must exist`. No row is written.
Inserting a null `customer_id` is a different refusal, from the database.
[record_state_conformance.rb](record_state_conformance.rb) runs both on the shop.
`::Order::Id` accepts the id from a saved order and refuses nil.
`::Order::Id?` accepts nil. One return type for every phase is the
optional one. `::Order::Id` describes only the phases after a successful
save, destroy included.

## GlobalID for records

This contract lives in a folder of its own: [contracts/gems/globalid/global_id](../contracts/gems/globalid/global_id/README.md).

## Models that the booted copy reports

The writer conformance also reports each model's table name and the methods it answers above `ActiveRecord::Base`, from the booted copy. Where the copy's model file is the checked one, the schema scan takes that table name, so a model such as `Leaf` (table `leaves`) or `Oauth::Client` (table `oauth_clients`) is a model, and the model, its query, and its rows answer each listed method no contract types, untyped.

A model written as `Oauth::Client` counts only where the booted copy reported its table and the app writes each outer name as a module; the signature then declares those modules. A model's constant whose value no rule types, such as `10.minutes`, is declared untyped. A named scope's own query interface also answers the query's other methods and the model's class methods, `where.missing` and `where.associated` give the query back, and a datetime column takes a range of times in `where`, which the conformance checks with closed and open ends.

## Migration compatibility

[Migration.lean](../lean/Migration.lean) models caller reads, `update!` writes,
and association reads across an old and a new schema and model snapshot.
`compatible_implies_valid` proves that an operation accepted by
`checkCompatibility` is valid in the new schema. Separate theorems establish
that dropping a column breaks its reads and writes, tightening `null: true` to
`null: false` breaks nullable writes while preserving non-nil writes of the
same type, relaxing `null: false` to `null: true` preserves writes while
breaking non-nil reads, dropping a foreign key breaks the association that
depends on it, and changing an association kind or target breaks callers that
expect the old shape.

[migration_compatibility.rb](migration_compatibility.rb) generates RBS for both
versions through `PortableSchema` and the keyword sets of [the update contract](../contracts/gems/activerecord/updates/), measures the same
caller files on both versions with `Portable.measure`, returns the newly broken
calls with their path, line, column, id, and message, and emits a Lean
certificate checked by `lean`. [migration_compatibility_test.rb](migration_compatibility_test.rb)
checks safe column additions, column removals, null-constraint tightening and
relaxation, column type changes, foreign key removal, association kind and
target changes, and rejects a tampered certificate that claims a breaking
migration is compatible.

[migration_conformance.rb](migration_conformance.rb) checks the same ten scenarios in
Active Record 8.1.4.1 against an in-memory SQLite database:

~~~sh
(cd test/fixture/shop && bundle exec ruby ../../../verification/models/migration_conformance.rb)
~~~

Two runtime behaviors differ from a naive static expectation and are kept
visible:

- Changing a text column to integer causes `order.note&.upcase` to raise
  `NoMethodError` at runtime and in the checker, while `order.update!(note: "gift")`
  casts the string to `0` in Active Record instead of raising, whereas the
  static contract rejects the string write with `Ruby::ArgumentTypeMismatch`.
- Dropping `coupon_id` while leaving `belongs_to :coupon` causes `order.coupon`
  to return `nil` silently in Active Record (calling `order.coupon_id` raises
  `NoMethodError`), whereas `PortableSchema` drops `def coupon` with reason
  `no matching keys` so the static checker refuses `order.coupon`.

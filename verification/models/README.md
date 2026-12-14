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

## Model declaration commands

[DSL tracing](dsl_trace.rb) observes the shop boot in a separate process.
It records calls directly from app/models to six selected macro names.
It checks the resulting attribute type, alias, association kind or primary
abstract class. [The generator](dsl.rb) checks the caller with Prism,
the loaded method's owner and parameters against the source inventory,
and the implementation file against the checksummed gem archive.
It writes dsl_trace.json, app/dsl.json and app/dsl.rbs.

Of 20 calls, 17 produce command overloads. The remaining two scopes and
one extension block stay in the report. The signatures use void because
the modeled use discards the result. These are observed combinations of
arguments for the shop. They cannot describe all valid calls in a changed
application, and a call that failed during boot cannot be recovered.
The typed id factory rule is specific to the shop's storage pattern and
assumes an unchanged class cache. Its type argument distinguishes
Order::Id from Customer::Id. Other type objects use nominal identity.

[Command checks](dsl_callers.rb) accept the 17 original calls and reject
14 mutations. These check the recorded contract. Rails itself accepts
some mutations. For example, using Order::Id.type for customer_id makes
an integer read as an Order::Id and raises TypeError on reading an assigned
Customer::Id. The tracing script conformances this on a separate subclass.

[Commands](../lean/Commands.lean) proves that a finite two-way membership check
is equivalent to equality of accepted patterns. The [translator](dsl_certificates.rb)
encodes the trace and independently reparsed command overloads with a shared
token table. CommandsShop.lean proves equality for the supported patterns
and exhibits the swapped key as a combination admitted by independent
parameter unions. This checks tuple preservation. Ruby extraction, the
translation to tokens, subtyping, inherited calls and Rails semantics
remain outside this proof. The whole-shop report retains new errors such
as the missing class method K.[] in the typed id implementation.

## Table identity and payload types

[Key conformance](id_trace.rb) checks each active subclass of TypedId against
the constructor inventory. Its inherited square-bracket factory calls new
without changing the argument. Both direct construction and casting an
existing key of the right class preserve the payload. A key of another
table raises TypeError. A Customer::Id constructed with "017" keeps the
string in memory. After an SQLite save and reload the payload is 17.
The experiment leaves the fixture's code and signatures untouched.

[Key signatures](id_signatures.rb) specialize the two class factories
and converters. The final measurement uses key_models.rbs and key_scopes.rbs
in place of app/models.rbs and scoped.rbs. Ordinary database key usages
specialize the payload to Integer. A directly constructed Order::Id[T]
preserves T, including a string or nil. The generic converter describes
only primitive inputs. The per-key interface adds the matching wrapped
input and specializes the result. Steep's choice of method in an
intersection depends on ordering, so [the caller check](id_callers.rb)
exercises both the generic and specific paths. This is a limited domain
for a reviewed converter source digest, not a rule for all key classes.
It assumes no later subclasses or factory replacements.

[Keys](../lean/Keys.lean) proves preservation and rejection for abstract tagged
keys and compares two parser models on three-digit ASCII strings starting
with zero. The string cast uses decimal parsing. Deserialization calls
Integer without an explicit base. The smallest successful disagreement
in that domain is "010", yielding 10 and 8. Of 100 inputs per class, 8
agree, 56 yield different values, and 36 raise ArgumentError on decode.
[Conformance comparison](id_conformance.rb) matches all 200 results against Lean.
These are direct conversion calls. The corpus does not establish that a
database adapter feeds those strings to the decoder. The normal database
round trip above uses integer storage.

## Shared model concerns

[Concern conformance](concern_trace.rb) distinguishes the module that defines
the class methods, direct hosts where included executes, records where
instance methods run, and relations where scopes run. Coupon and Customer
directly include Labelled. GiftCoupon inherits it and runs newest_first on
its own relation. Order alone includes Order::Printable. The probe checks
a nil note, two range endpoints and a note outside the printable interval.
It also conformances an email read that succeeds only on Customer.

[Concern extraction](concerns.rb) checks the implementation of the three
Active Support hooks against the archive inventory. It collects the bare
reader calls in string interpolations. Every host must supply the reader.
The resulting type includes each host's result and nil for these readers.
Only the two exercised scope and class method patterns are supported.
The installation interface supplies the commands used in the included
block, without restricting scope calls elsewhere on the model.
A temporary source copy adds an implements comment at the class_methods
block of Labelled. Its endless method has no separate line for a self
annotation. The module's self interface supplies that information.
The original fixture and all source line numbers are preserved.

[Callers](concern_callers.rb) check the concern bodies, six uses, four
invalid consumers and four mutations inside the concerns. An additional
consumer exercises the localized model name. The conformance installs an array
translation through the standard I18n backend and records the Active Model
and I18n method sources for comparison with the locked archives. The model
name returns the array, and interpolation still produces a String. The RBS uses `top` for
`label_prefix`, and Steep rejects a consumer that promises String for it.
The experiment assumes the observed hosts, model attributes and standard
model name dispatch.
[Concern](../lean/Concern.lean) proves a coverage test for optional reader
definitions and the need to include each host's possible return tags.
[The bridge](concern_certificates.rb) checks the shared id, note and
status signatures, the missing email reader on two hosts and the
counterexample to a String-only translated result. It abstracts enum
labels to strings and uses the observed attribute set.

## GlobalID for records

The checker uses the locked GlobalID, URI, and Base64 archives. A
synthetic Rails application runs the GlobalID Railtie and creates test
records in SQLite, including a composite key with an escaped slash.
The conformance checks the default and explicit app names, round trips from
both URI and URL-safe parameter strings, missing IDs, and parse failures.

The signatures give the ordinary identification mixin to Active Record.
On successful creation the parameter is a string. Parsing can return
`nil`, and the decoded model ID can be a string or an array of strings.
Lean computes the encoded parameters seen in the conformance and proves that
its encoder emits no padding. Signed Global IDs, custom locators, and
arbitrary option hashes are outside this contract.

## Results of model reader expressions

The checker follows already typed, zero-argument readers through a
single expression in an ordinary model method. It recognizes Active
Support's `present?` on the observed scalar and temporal types, and
`String#split` with a nonempty literal separator. It records the
source location and receiver types behind each signature.

The signatures describe normal returns. A nullable reader followed by
`split` still fails on `nil`, and the checker preserves the diagnostic
in the method body. Ruby conformances the primitive operations without
loading the target models. Lean checks the result shapes and Steep
rejects callers that expect a different result.

The checker also recognizes the conditional form that returns `nil`
when an integer reader is `nil`, then takes the maximum of a
subtraction result and a literal floor. The normal result is an integer
or `nil`. The guard cannot establish that a second operand is present
or that rereading the first operand returns the same value. The conformance
exercises both failure paths, and Lean proves that the successful
arithmetic respects the selected floor.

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
versions through `PortableSchema` and `PortableUpdates`, measures the same
caller files on both versions with `Portable.measure`, returns the newly broken
calls with their path, line, column, id, and message, and emits a Lean
certificate checked by `lean`. [migration_compatibility_test.rb](migration_compatibility_test.rb)
checks safe column additions, column removals, null-constraint tightening and
relaxation, column type changes, foreign key removal, association kind and
target changes, and rejects a tampered certificate that claims a breaking
migration is compatible.

[migration_conformance.rb](migration_conformance.rb) conformances the same ten scenarios in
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

# Queries

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Query paths and two ways to lose a non-nil value

[Model conformance](../models/models.rb) boots the shop on in-memory SQLite and inventories
attributes and associations. It writes app/models.json with input digests,
source locations, assumptions and counterexamples, plus app/models.rbs.
The 20 signatures are fixture-specific templates for exercised calls.
Only the enum labels come from the live mapping. Count these separately
from automatically recovered gem methods. The structural interfaces describe
a subset of query chains. In particular, rejecting an unknown status in a
query enforces the declared vocabulary. Rails can still query a raw value
outside that vocabulary. The typed id payload assumes ordinary database
decoding. Direct construction with arbitrary values is outside this contract.
[Callers](../models/model_callers.rb) checks eight valid paths and ten negative cases.

[Enum](../lean/Enum.lean) proves that ordered inverse lookup returns nil exactly
when no entry matches, and all labels round-trip exactly when distinct
labels have distinct codes. The model starts after adapter decoding and
uses string equality. SQLite accepts an unknown string in a NOT NULL
column. Both reload and pluck then give nil. With two labels for the
same code, assigning b and reloading gives a.

[Pluck](../lean/Pluck.lean) characterizes the absence of nil in a projected SQL
result and proves what happens when an unsaved target with a missing
attribute is appended. In the shop, loading line_items and then calling
build changes pluck(:sku) from ["sample"] to ["sample", nil].
The SQL relation case assumes freshly decoded rows. Mutating a cached
record or using a custom projection needs separate analysis.

After generation, [the certificate checker](../models/model_certificates.rb)
reparses the experimental RBS and the production fixture, checks their
reader and pluck types, and emits app/Status.lean. The theorem covers
every decoded string for this mapping, conditional on the Rails lookup
model and the trusted Ruby translation. Rails execution and the choice
between the SQL and loaded paths are observations. The production
signatures never enter the isolated Steep projects.

## Scope receivers and extension methods

[Scope conformance](scope_trace.rb) boots a fresh in-memory shop, creates orders
in reverse timestamp order and checks both association results. The lambda
runs on an Order relation. Coupon's block defines a method on an extension
module. The method itself runs on a collection proxy. Customer and Coupon
both have orders, yet only the latter proxy answers paid_total. A pending
order and an unrelated paid order test both filters. The saved-owner empty and nonempty
sums return Money with 0 and 30 integer cents respectively.

[Ordering rules](scope_rules.rb) accept a parameterless lambda with a
single literal order call and check the column against its reflected target.
[The shop adapter](scopes.rb) adds these two overloads and one guarded
extension template to scoped.rbs. The scope measurement replaces app/dsl.rbs
with this file. The project uses the existing Implements annotations for
the definition module and the proxy self. No Ruby file is removed.
The extension result, readers and supported order expressions remain
shop-specific. In particular the experiment does not type arbitrary SQL
aggregates or other query methods on those proxies.

[Call checks](scope_callers.rb) cover three original declarations, three
consumers, both falsy returns and eleven mutations. Returning nil or false
uses the original relation. An integer, true and an object with order but
no relation API fail at runtime. SQLite rejects an unknown ordering column.
These failures are checked in isolation. The accepted callback return type
is deliberately limited to the observed capability and the two fallbacks.

[Scopes](../lean/Scopes.lean) proves the fallback rule for five abstract result
kinds and explains why a target alone cannot classify association-specific
extensions. [The bridge](scope_certificates.rb) independently parses the
two RBS callback receivers and unions for ShopScopes.lean. The mapping to
abstract kinds assumes a relation with the required capabilities. The proof
does not establish SQL validity, model identity or Rails dispatch.

## The two zeros of an ungrouped sum

[Aggregate conformance](aggregate_trace.rb) found a counterexample to a
Money-only result for paid_total. Two owners with no orders yield different
values. For a saved coupon, SQL NULL goes through the decoder as zero and
produces Money.new(0). For Coupon.new, the association uses a relation
marked none. Its calculation returns the integer 0 immediately. Calling
cents on this result raises NoMethodError. An empty IN list still goes
through the decoder. Loading an association and building an unsaved
item does not add the item to the SQL sum.

[The rule](aggregates.rb) checks the pinned Active Record calculations
source against the gem archive and the loaded methods. It matches four
conversion bodies structurally with Prism and checks the verified stored
argument of the wrapper constructor. Money.new("17") keeps its string
through cast and serialize. Successful deserialize of "17" constructs an
integer payload. There is no requirement that every string decode.
The overloads describe a restricted domain. The DSL and conversion
experiments continue to use isolated signatures.

For a synchronous ungrouped column sum without a block, the rule emits
Money[Integer] | 0 for the shop extension and its sum. Grouping returns
a hash and is outside this contract. The conformance, method locations and
assumptions are in aggregates.json and aggregate_rule.json. The converter
signatures are in conversions.rbs. [Caller checks](aggregate_callers.rb)
exercise five valid and five invalid return contracts, including a claim
that paid_total always returns Money.

[Aggregate](../lean/Aggregate.lean) proves coverage and the exact range of the
abstract result for arbitrary integer inputs or a missing SQL result,
including the separate bypass path. [Certificates](aggregate_certificates.rb)
reparse both RBS return unions and check them against this range. The
integers of this model are unbounded. The proof assumes successful SQL,
the reviewed Rails branch selection, and the Ruby conversion model. It
does not guarantee that each integer can be stored by a particular adapter.

## Selected columns on a named scope

[The SQL conformance](selection_trace.rb) seeds placed and unplaced orders.
It records the anonymous owner of newest_first and checks that neither
Order instances nor Order.all expose it. A checker-only module called
Order::PlacedExtension gives the block an implementation target in the
temporary copy. It introduces no constant in the running application.
[The generator](selections.rb) matches the exact shop definition and
checks the installed query and named scope files against the archives.

Starting from Order.placed, a single status or total symbol passed to
select starts or extends an explicit projection. Reselect replaces it.
Joining customer and ordering through newest_first preserve the selected
columns. The default and both-column states have the same two readers,
but only the latter retains total on a subsequent select(:status).
The generated interfaces distinguish all four states. In the sample,
unselected id returns nil while reading an omitted total or status raises
ActiveModel::MissingAttributeError. Select with a block yields an array
and is outside the generated signatures.

[The caller checks](selection_callers.rb) agree with 48 reads after
24 transitions, including 16 missing attributes. They also reject
newest_first on an ordinary record and two more invalid chains. Checking
the original scope body removes two errors and one warning across the
same 36 files. The remaining 39 errors and 118 warnings include 62
untyped calls. The selected stage adds no new diagnostics.

[Selection](../lean/Selection.lean) proves that the finite state transition
agrees with a list of selected columns for arbitrary sequences of the
six modeled operations. [Certificates](selection_certificates.rb)
compare all 24 generated RBS transitions and their reader sets with the
model and SQL observations. The theorem assumes a fresh base relation,
stable extension dispatch, ordinary join semantics and simple column
symbols. It concerns available readers after a successful first! call.
It does not guarantee a row exists, prove SQL generation, or describe
mutated records, aliases, eager loading, merges or a different schema.
Reader result types use the shop enum and integer-backed Money decoder.

## Joined projections and later association reads

[The join conformance](join_trace.rb) creates orders with matched and missing
targets. It exercises two direct belongs_to associations, three join
methods and five qualified pluck calls per combination. It compares
fresh and loaded relations, checks both positions of the returned tuples
and records the actual decoders. The output includes the emitted SQL,
the join target source, the schema digest and the pluck implementation.

[The generator](joins.rb) refines the Order class calls in `joined.rbs`.
It keeps the existing union overload for callers without a single known
association. For example, the following two queries have distinct types.

| Qualified projection | Result |
| --- | --- |
| `Order.joins(:customer).pluck("customers.name")` | `Array[String]` |
| `Order.left_joins(:customer).pluck("orders.id", "customers.id")` | `Array[[Order::Id[Integer], Customer::Id[Integer]?]]` |

The target's own nullable email column stays optional even on an inner
join. A base column gains no extra nullability on a left join. The
[caller checks](join_callers.rb) accept 33 uses and reject 16 incorrect
types. The scope of these overloads is the shop SQLite schema, the
observed decoders, unmodified queries, qualified column strings, and
ordinary synchronous SQL. Changes to joins, scopes, aliases, decoding
or constraints require new evidence.

The portable check gives `joins`, `left_joins`, and `left_outer_joins`
the association names it already resolved, and a string for a join
written by hand. `left_joins` and `left_outer_joins` return `_Left`,
whose `pluck` of the other table's `id` is optional. `joins` returns
the model's query. `distinct` returns that same relation. The conformance
deletes the parent: the inner join drops the row, the left join keeps
it with a NULL id, a loaded association still answers the parent, and
a fresh read does not.

The association reader remains nullable. Deleting a customer after the
join removes the order from a new inner result, whereas the left join
still emits a row with a NULL target. The earlier record returns the
cached customer after a read or preload. A cold or reset association
returns nil, and reloading the association clears the cached customer.
Omitting the foreign key in a partial select can raise a missing
attribute error before any lookup.

[Joins](../lean/Joins.lean) proves the exact possibility of NULL when column
nullability and join matching are the only constraints. The cache model
assumes an unchanged in-memory key and separates a match at query time
from visibility at read time. [Certificates](join_certificates.rb)
reparse each qualified return type and check the 42 positions against
the model and 12 deletion traces against the cache rule. Ruby supplies
the dispatch, schema flags, decoder identities and observations.

## Candidate model receivers in the shop

[The consumer trace](consumer_trace.rb) records public methods on seven
loaded models, including a model without a table. [The scanner](consumers.rb)
collects direct calls on required arguments and a simple constructor
store in Checkout, Restock and ReceiptPrinter. It stops attributing
calls to a local after its first simple reassignment. The scanner is
limited to these bodies. It does not analyze arbitrary control flow,
dynamic delegation or callers outside the observed model set.

[Receivers](../lean/Receivers.lean) proves exact filtering within that inventory
and monotonicity under new requirements. [Certificates](../returns/receiver_certificates.rb)
check all six candidate lists. These are necessary name constraints for
explicit methods. Neither uniqueness nor membership proves the semantic
type of a Ruby argument. The signatures for the three services are
shop-specific templates with explicit assumptions in consumers.json.

For example, Restock can read orders from Customer, Coupon and GiftCoupon,
and skus can read line_items from either Customer or Order. The same
orders method on Coupon is insufficient for Checkout.place. Creating an
order there fails validation for the missing customer. ReceiptPrinter.lines
uses a separate interface requiring a Money total with an integer payload.

The [consumer check](consumer_callers.rb) rejects six bad calls and
identifies a failure in the original ReceiptPrinter.latest. Deleting the
customer after the inner join makes last_order a call on nil. A guarded
copy using safe navigation passes and restores the next two checks.
The original fixture stays unchanged. Across all 36 files, the experiment
reduces untyped calls from 62 to 35 and warnings from 118 to 88. Errors
rise from 39 to 40 with the reproduced failure as the only new diagnostic.

## Model queries and association methods

The model query stage derives a record of accepted field names from the
schema-backed columns and recognized `belongs_to` declarations. It uses
that record to type ordinary hash-form `where` and `create!` calls.
A `belongs_to` may also take `counter_cache:` and `touch:`, as `true` or a
symbol: they write the parent when the record changes, and the conformance
checks that the reader still returns the parent. A declaration that no
contract types keeps an untyped overload beside the typed ones of its
kind, so the typed overloads do not refuse it.
A query also takes a Symbol for a string column, which it serializes as
its name, and a hash under the model's own table name
(`where(parcels: { label: "x" })`, and in `where.not`) that holds the same
columns. The conformance checks both against the plain query.
`new`, `create!`, and a column writer take a Symbol for a string column
too, which the column casts to its name; the conformance checks both.
A `has_many` collection answers `any?` without a block as a bool, and
`select` with columns, not a block, as a query of those columns only,
which stays untyped because its records lack the other columns.
A record answers `[]` with an attribute's name as its reader does, and
any other name untyped. A column whose reader the model replaces keeps
Active Record's writer and `[]` of the stored value. The conformance checks
both, with an enum and an alias.
Each column also answers `name?` with `bool`: the conformance checks that nil,
zero, and a blank string give false, a value gives true, and a replaced
reader is read through. A model that defines `name?` itself keeps its body.
Query values may include arrays of the corresponding field type.
A scalar column also takes a set of that type, which uses the array
handler, and a range, whose ends are bound as the column, including a
nil end. A `belongs_to` name takes the record, nil, or a list or set of
records. The search result stays the model's query. A string range on
an integer column is cast, so it does not select by that text. The
conformance checks a finite range, an endless range, a set, an empty set,
`where(shelf: shelf)`, and that cast.
An integer column also takes a record, which stands for its id
(`where(shelf_id: shelf)`): the predicate builder replaces any value that
answers `id` by its id. The conformance checks it on the primary key and on a
foreign key.
A zero-argument `where` yields a `where.not` receiver. Filtering,
negating, ordering and limiting retain the model.
A String passed to `where` or `where.not` is a SQL fragment, with its
binds after it (`where("id = ?", 1)`): the rows it selects are untyped,
but the result is still the model's query, as `_where!` wraps the text in
`Arel.sql`. The conformance checks a plain, a positional and a named fragment.
The query interface retains the model through filtering and exposes
`exists?` and `destroy_all`. Constructor signatures cover a single
record and an array of attributes, including ordinary has-many
collections. The record also takes, untyped, every other writer the model's own
class body makes (columns of another type, `has_one` and `has_many`
writers with their `_ids`, `has_secure_password`, `attr_accessor`, and
`def x=`), because Active Record hands each key to its writer.
`Model.new` takes the same record, or a `ActionController::Parameters`,
and yields the record, but only where that list is all the writers:
no included module, no macro outside the known list, a direct
`ApplicationRecord` child, and a base that only marks itself abstract.
The conformance checks that `new` returns the class, yields the record,
builds the STI subclass, and refuses an unknown key and unpermitted
parameters; [ModelQuery.lean](../lean/ModelQuery.lean) proves `new`
builds one record where `create!` does and refuses an array.
Where `new` is typed, each column's writer takes and gives back its
field's type, since Active Model assigns a hash through
`public_send("#{key}=")`: the conformance checks that a writer gives back
its value and leaves the record as `new` with that key does, and
`assign_one` proves a one-key hash is that writer's call. Enum and alias
writers keep their own contracts, and a model's own `def x=` stays.
Where `new` is not typed, such as a model with Devise's `devise` macro,
[the writer conformance](../models/writer_conformance.rb) boots a copy of the target
in its test environment and lists the writers the model's class and the
modules it mixes in define above Active Record, leaving out the generated
attribute and association methods. The other column writers are Active
Record's and get the same types, when the model's file has the digest the
checked tree has and nothing above Active Record defines `method_missing`.
Recognized association declarations keep their literal
name and options. Simple scope lambdas use the target model's query
interface as their receiver.

The conformance uses temporary SQLite tables and the locked Active Record
implementation. It verifies a query comparing an associated record,
single and batch construction, and normal and aborted destruction.
A creation that rolls back can still return an unpersisted model.
A relation's `destroy_all` can still return a record whose callback
cancelled the deletion. The signatures describe the returned values.
They make no persistence claim.

`primary_abstract_class` is a contract of its own:
[contracts/gems/activerecord/primary_abstract_class](../contracts/gems/activerecord/primary_abstract_class/README.md).

For the locked `Relation#each` delegation, iteration yields the relation's
record type. On normal block completion it returns the records array.
Without a block it returns an enumerator with the same element and result
types. The conformance checks a relation, an association collection, an empty
relation, and rejection of an extra positional argument.

For conventional SQLite datetime columns, readers preserve `Time`,
`ActiveSupport::TimeWithZone`, and `nil` as possible results. The conformance checks
both Rails timezone settings, NULL on reload, a required field before it
has been assigned, and epoch seconds in both modes. This contract relies
on standard codecs and supported writes to the datetime fields.

For Postgres timestamp columns, readers add `Float` to that union:
Postgres stores `infinity` and `-infinity`, and the Postgres type casts
them to `Float::INFINITY` and `-Float::INFINITY` before Rails sees a time.
`temporal_postgres_conformance.rb` runs in the target's bundle against the
database `SIGFACTORY_POSTGRES_URL` names, in a table of its own that it
drops. It checks the loaded Postgres and time zone sources against the
archive, and observes both time zone settings, NULL, an unset required
field, epoch seconds, and both infinities. `ModelQuery.lean` proves that a
finite stored time reads as the SQLite contract does and that each
infinity reads as a Float. Without the URL the columns stay untyped.

Literal `validates` declarations on known string columns can carry
contracts for built-in presence, maximum length, regular-expression
format and uniqueness options. The conformance checks a valid row and each
rejection. The signatures check declaration arguments, and attribute
readers keep their schema types. Uniqueness reflects the validation-time
query.

A zero-argument class factory can return the local bound to its
model's `create!` call after creating a known child association. The
contract covers its normal return. An association write that raises
can still leave a partially persisted record.

Nested maps over literal integer ranges can build a string from sampled
letters and joins. Sampling requires a known nonempty source array.
Ruby conformance checks ordinary sampling and the empty-array cases, and
Lean checks the inferred expression tree before the result enters the RBS.

[ModelQuery.lean](../lean/ModelQuery.lean) models the nominal record type across
filtering and the result shape for single and batch construction. The
certificate checks the schema-derived fields and return types parsed
back from the RBS. Custom SQL, arbitrary scope expressions and
associations with unsupported options remain unresolved.

### Ordered finders

The checker builds model-specific `order` signatures from known columns
and the `:asc` and `:desc` directions. Ordering a model, relation, or
supported association preserves the model in the result. The SQLite
conformance checks both directions, existing association order, and the
already-loaded and limited relation paths.

`last` returns a record or `nil` when called without a count. With an
integer count it returns an array of records in relation order, including
an empty array for zero or an empty relation. Lean checks these result
shapes on the ordered rows. Steep rejects an unknown column, an invalid
direction, and a call that assumes a record exists.

`order` also takes the literal `Arel.sql` gives, as written SQL, on a
model, a relation, and an association. `Arel.sql` with no binds gives an
`Arel::Nodes::SqlLiteral`, a `String`, and gives a literal back as it is;
with binds it gives a bound literal, which stays untyped. The conformance
checks each case and an order by `Arel.sql("id DESC")`, and
[ModelQuery.lean](../lean/ModelQuery.lean) proves the three cases of
`arelSql`. A plain String is taken where it is one of the model's columns,
alone or with `ASC`, `DESC`, `asc`, or `desc`, each written out as a
literal type, so a misspelled column is still refused. The conformance checks
both cases and that any other string raises. Other forms Rails takes,
such as a table prefix, stay refused. Adapter-specific expressions are
outside this signature.

### Enum fields and selected query results

Literal string-backed and integer-backed enums provide nullable unions
of decoded labels for readers and `pluck`. Integer-backed declarations
can use a positional array of labels or an explicit map. Assignments and
creation use declared labels, as strings or symbols, and known storage
codes. The conformance checks those three inputs apart: each stores its code
and reads back the label. Nil clears a nullable enum. A symbol that is
not a label, and a decimal string in place of an integer code, are
refused. Query filters
also admit raw strings, symbols and integer codes for integer-backed
columns. An unrecognized stored value can be selected while decoding
to nil.

Shared storage codes preserve the assigned label before a reload and
decode to the first registered label after a reload. The reader and
loaded-collection `pluck` signatures retain every declared label. Mixed
storage types, repeated labels and custom decoders remain unresolved.

The query interface also covers single-column `pluck` for recognized
columns, `first!` on an ungrouped model relation and `includes` for a
recognized association. Collection `pluck` allows nil for unsaved
records in a loaded association. [Enum.lean](../lean/Enum.lean) proves that
every decoded result is a declared label or nil and that the first
matching code determines the decoded label. The certificate checks the
canonical label for each storage code and the emitted enum declaration.

### Nominal identifier codecs

The identifier stage recognizes the checked `TypedId` codec by source
digest and connects literal `attribute` declarations to their
`Class.new(TypedId)` subclasses. Database integer columns retain their
nominal model identifier type in reads and `pluck`. Creation and
query filters also allow the plain integer and string inputs accepted
by the codec. A tagged identifier from a different model is excluded.

The conformance uses in-memory SQLite and checks scalar casts, typed query
results and both direct and query-time rejection of another model's ID.
Association ID arrays retain nil because a loaded collection can hold
an unsaved record. [TypedIdentifier.lean](../lean/TypedIdentifier.lean) models
the tag check, serialization and nullable decoding. Its certificate
checks the declared brand through the reader, query record and finder
signatures. Arbitrary custom codecs and nonconventional association
keys remain unresolved.

### Money attributes and aggregates

The money rule recognizes the checked integer-cent codec by source
digest. Literal `attribute ..., Money::Type.new` declarations then
supply nullable money readers and inputs that accept either money
values or integer cents. The same contract applies to query fields and
single-column `pluck`.

An ungrouped SQL `sum` substitutes zero for a missing result before
decoding. It returns a money value even when there are no matches.
An explicit `.none` relation bypasses that operation and returns the
integer zero. These branches give the portable `sum` its
`Money | 0` return type. Empty `minimum` and `maximum` return nil.
[MoneyAggregate.lean](../lean/MoneyAggregate.lean) models both sum branches,
the nullable extremes, and addition on integer-cent amounts. Grouped
aggregate results and block-form sums are outside this rule.

### Named association extensions

The association rule recognizes a local module used as a literal
`extend:` option on an ordinary `has_many`. The module must add
zero-argument methods that return simple literals. Names already used
by the Active Record relation or collection proxy are excluded.

The generated collection type keeps the target model's existing
methods and the extension's methods. In ordinary relation dispatch,
`where`, `where.not`, `order`, `limit` and `includes` keep the
extension on the returned relation. The conformance checks those steps and
also checks an independent model query and array conversion.
[AssociationExtension.lean](../lean/AssociationExtension.lean) models attachment
and retention. The certificate verifies the specialized RBS results
and checks that creation and projection retain their original types.

Literal `through:` and `as:` declarations can be checked as macro calls
while their readers remain unresolved. Alternate current scopes,
overriding extension methods and dynamic module expressions remain
outside this rule.
A query of a `has_many :through` association, such as
`user.issue_assignments.where(delivered: false)`, is a relation of the
target and takes `delete_all`, which gives the count; the conformance checks
that it deletes only the selected rows. The association itself still
refuses `create!` and `destroy_all`.

### Named scopes and anonymous extensions

The named scope rule recognizes zero-argument lambdas with literal
nil conditions in `where` or `where.not`. It also recognizes
declaration blocks that define zero-argument ordering methods over
known columns. The generated relation keeps the named-scope methods
through ordinary query steps. A checker annotation connects the
anonymous declaration block to a synthetic module so its body is
still type checked.

Any other scope without a block, whose lambda takes only required
positional arguments, is a plain scope. Rails runs its body on the
model's relation and gives back what it returns, or the relation when
that is nil. So the body is checked as returning the model's query, and
the scope reader returns that query, on the class and on the query
itself; each argument is untyped. The conformance checks that a scope called
on a relation narrows that relation.

A relation also answers the model's public class methods (`def self.x`),
run scoped to it, as the conformance checks. The model's own signature for
them is an untyped skeleton, so the query declares each one untyped too,
unless a relation method of that name answers first.

[The named scope contract](../contracts/gems/activerecord/named_scopes/) models the selected relation, the
fallback for a nil scope body and the addition of scope methods.
The conformance also compares filtered results with an independent
relation. The RBS certificate checks the generated scope reader,
query results and ordering-method return. Dynamically computed scope
bodies and extensions with arbitrary method bodies remain unresolved.

A datetime column also takes a `DateTime` in `create`, `new`, and `update`, where the conformance writes one and reads the same instant back.

Active Record runs the scope lambda of an association, such as `has_many :votes, -> { where(comment_id: nil) }`, on the target's relation, not on the declaring class. Where no row types the association and the call names one model plainly (by `class_name`, by the `source` of a through, or by its own name matched to one table), the declaration takes `^() [self: ::Target::_Query] -> untyped` before the untyped one, so the lambda's queries check against the target's columns.

`joins` also takes the model's associations the contract did not resolve, several associations at once, and a Hash of nested ones, and returns the model's query: an inner join keeps the model's rows. The left forms answer untyped for those, because the other table's columns may be NULL. `where` takes a Hash under any Symbol key whose value is a Hash, which Rails reads as a joined table's conditions; those conditions stay untyped. A Hash under the model's own table name also falls to that overload when its first overload refuses it.

`includes` also takes several associations, nested ones in a Hash, and those the contract did not resolve, and keeps the model's query. `exists?` takes an id or conditions, untyped, and answers a bool. `count` takes a column or a SQL fragment and answers an Integer. `pluck` of one column keeps that column's type. Two columns, including the same column twice, return a pair in the order asked for, and a column with no value is nil inside the pair. Three or more columns return a row whose elements stay untyped.

Each column also has its dirty predicates, `name_changed?`, `name_previously_changed?`, `saved_change_to_name?`, and `will_save_change_to_name?`, each with optional `from:` and `to:` and a bool result. The conformance checks them on the locked Rails before and after a save. A def of the model's own keeps its body.

`find_by` and `find_by!` also take the conditions `where` takes, after the single-column arms: Active Record runs them as `where(...).take`, which the flow contract anchors in the locked source. So several keys, and an association's key, are checked as `where` checks them.

A column no type is read for, such as a float, and a belongs_to the contract did not resolve are keys of the conditions too, with an untyped value: Active Record reads them as conditions, so the key is checked and the value is not.

`where` also takes a Hash with String keys, each a column or a table's column after a dot, with untyped values. The conformance checks both forms against the Symbol key.

`distinct` takes any value and reads it as true or false, as `distinct(value = true)` does. `pluck` also takes a column no type is read for, such as a float, and gives untyped values for it.

### How the stage writes

The stage works in two steps ([portable_model_queries.rb](portable_model_queries.rb), `render`).
It first collects one sheet a model ([portable_model_sheet.rb](portable_model_sheet.rb)).
A sheet holds three tables by key, a key being a column, an enum, an alias, a nested attribute, or a writer of the model's own: the type `create!` and `new` take for the key, the type `where` takes, and the type `pluck` gives.
It also holds the members of each declaration the model gets, by the family that adds them: the class, the relation (`_Query`), the collection (`_Rows`), the where chain, and the relation after a left join.
A family reads the sheet's tables, adds its keys or its members, and says what it found, which becomes the model's row of the report.
Then the stage writes each sheet.

A family is one method of the stage (`conditions`, `macros`, `aggregates`, `joins`, `plucks`, `orders`, and the rest) or a contract in a folder of its own ([contracts/README.md](../contracts/README.md), "A contract of the model queries").
The first that moved is the attribute alias contract, [contracts/gems/activerecord/attribute_aliases](../contracts/gems/activerecord/attribute_aliases/README.md).
The stage runs the families by turn, each over every sheet, in this order:

1. `sheet` makes a model's sheet with the keys of its columns, its `belongs_to` associations, and its enums.
2. The place `model_keys`: the folder contracts that add keys.
3. The families of `KEYS`: the keys of the model's own, which leave a name that an earlier key took.
4. The families of `MEMBERS`: they read the whole tables.
5. The place `model_members`: the folder contracts that read the whole tables.

No family writes into the signatures, and the order of the members in a declaration is one list in the sheet (`PortableModelSheet::ORDER`).
So a family can move into a contract folder of its own without the others changing, and [declared.rb](../signatures/declared.rb) compares the signatures before and after such a move with the order of writing aside.
A family moves once every family that is still a method here and reads what it found has moved: the folder contracts of `model_members` run after the methods.

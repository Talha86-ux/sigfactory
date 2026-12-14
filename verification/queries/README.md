# Queries

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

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

Literal `validates` declarations on known string columns are a contract
of their own, in
[contracts/gems/activemodel/validations](../contracts/gems/activemodel/validations/README.md).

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
The first that moved is the attribute alias contract, [contracts/gems/activerecord/attribute_aliases](../contracts/gems/activerecord/attribute_aliases/README.md), and the validation contract, [contracts/gems/activemodel/validations](../contracts/gems/activemodel/validations/README.md), followed it.
The stage runs the families by turn, each over every sheet, in this order:

1. `sheet` makes a model's sheet with the keys of its columns, its `belongs_to` associations, and its enums.
2. The place `model_keys`: the folder contracts that add keys.
3. The families of `KEYS`: the keys of the model's own, which leave a name that an earlier key took.
4. The families of `MEMBERS`: they read the whole tables.
5. The place `model_members`: the folder contracts that read the whole tables.

No family writes into the signatures, and the order of the members in a declaration is one list in the sheet (`PortableModelSheet::ORDER`).
So a family can move into a contract folder of its own without the others changing, and [declared.rb](../signatures/declared.rb) compares the signatures before and after such a move with the order of writing aside.
A family moves once every family that is still a method here and reads what it found has moved: the folder contracts of `model_members` run after the methods.

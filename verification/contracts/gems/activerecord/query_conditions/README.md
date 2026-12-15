# Query conditions

On a model, relation or collection, `none` takes no arguments and gives an empty query for the same model. A model that defines its own `none` keeps it.

A model gets two record types. `create_attributes` holds each key a record is created with, and `query_attributes` each key a condition names, with the values Active Record reads for it: the key's type or a list of it; for a type of one class or nil, also a `Set` of it and a range of the class with either end open; for an integer id, also a record, which stands for its id; and for a datetime, a range of times. A belongs_to takes its record, a list of them, or a `Set`. A column with no type and a belongs_to with no target are keys whose value stays untyped. A hash under the model's own table name holds the same keys again.

`where` on the class, the relation, the collection, and the relation after a left join takes the query record, a SQL fragment with its binds, or a hash of other tables' conditions, and with no argument gives the where chain, whose `not` takes the query record, a fragment, or a condition under one associated table name. `create!` on the class and the collection takes one create record and gives the record, or an Array of them and gives an Array. The relation answers `dup` with a copy of its own type, `exists?` with a bool, `count` with an Integer, `limit` with the relation, `destroy_all` with an Array of records, `first!` with a record, `first` with a record or nil, or with an Array of records when it is given a count, and `find_signed` with a record or nil.

The required finders take no count. They return a record or raise on an empty relation. Both sides of `or` must have the same model because a receiver built with `none` copies the other relation. Rails still checks whether the clauses fit together.

## What it stands on

- `activerecord`: `QueryMethods#where` and `WhereChain#not` (a String is wrapped in `Arel.sql`), `limit`, `or` with `or!`, `Relation#destroy_all`, `FinderMethods#exists?`, `first!`, `last!`, `take!`, and `first` (with `find_nth` and `find_nth_with_limit`, which take the records of a loaded relation or query a limit), `SignedId::ClassMethods#find_signed` (`find_by` on the id the signed id holds, or nil) and the relation's copy, which runs it in `scoping`, the predicate builder's handlers of a `Range` and a `Set` and its reading of a value that answers `id`, `Persistence.create!` and the collection's `create!`. The class's `where` and `create!` are its relation's, a line the model query stage stands on.
- `query_conditions_conformance.rb` runs where and create! on tables of its own in memory: a finite, an endless, and a cast range, a `Set` and an empty one, a record on the id and on a foreign key, an association's record, `Set`, and nil, a range of times with either end open, and a hash under the table's own name, also negated. It checks a negated condition on a joined table, a copy with the same rows and model, and `exists?`, `count`, `limit`, `first!`, `first` with and without a count, and `destroy_all`.

## Boundary

A negated table condition requires the table name and takes the other model's `query_attributes`. The name must identify one model sheet and must not hide a key of the current record. The writer considers association targets and the tables whose model stem a belongs_to names. This checks the condition itself. The caller still needs a join that makes the table available.

- Runs at `model_members` and writes to the `:types`, `:where`, `:create`, and `:finders` slots of each sheet. A model that defines `where` or `create!` on its class keeps its own. It says `class_where` and `class_create` on each sheet, which the stage's report row carries for the probes of construction, enums, joins, and nested attributes.
- The stage's `find_by` and `find_by!` take `query_attributes` too, by name.
- Where a contract before it names a type every key takes (`where_relation`, which [subqueries](../subqueries/README.md) says at `model_keys`), each typed key takes it last, and a loose key stays untyped.
- `QueryConditions.lean` decides that the query record holds each key with the values the rule gives its kind and type (`queryWritten`), that the create record holds each key of the writes (`createWritten`), and that where, create!, where.not, dup, or, first!, last!, take!, first, and destroy_all have their overloads (`methodWritten`).

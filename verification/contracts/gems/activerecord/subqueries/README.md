# Subqueries

A relation as the value of a where key.

## What it says

Every key of a model's `query_attributes`, which `where` and `where.not` take, also takes `::ActiveRecord::_Subquery`: a relation of any model, read as `key IN (subquery)`.
That holds for a column key and for a belongs_to key.

A relation meets `::ActiveRecord::_Subquery` through `arel`, a method that every relation answers and a record or a model's class does not.
The contract writes `arel` on the relation (`_Query`), the collection (`_Rows`), and the relation after a left join of each model whose table has the implicit id column and whose class body does not set the primary key.
The interfaces of a scope and of an association copy it from those.

It leaves out:

- the relation of a model with another primary key, or with none, as far as the contract writes nothing for it. With no select, Active Record raises for a composite key, and writes a select of no column for no key. This is a hole: the library surface writes an untyped `arel` on every relation the contract does not write it on, so such a relation still meets the type. The conformance shows that it raises with no select.

Its report, `models`, lists each model and whether its relation is a subquery.

## What it stands on

- `PredicateBuilder#initialize` registers a handler for a relation.
- `PredicateBuilder::RelationHandler#call`: a relation that selects nothing first selects its model's primary key, then the condition is `attribute.in(value.arel)`.
- `PredicateBuilder::AssociationQueryValue#ids`: a relation as the value of a belongs_to key stays a relation, and selects the association's primary key when it selects nothing.
- `QueryMethods#arel`: every relation answers it, with one optional argument.
- `subqueries_conformance.rb` runs in the bundle the conformances share, on tables of its own in memory. It runs where with a relation that selects a column, one that selects nothing, and one that reselects, as the value of a column key, of where.not, and of a belongs_to key, and sees the rows of the subquery each time. It sees that a relation that selects nothing selects its model's id. It sees that a relation of a model with no primary key runs with a select and does not run without one. It hands over what held, and the contract writes only when all of it did.

## Why it is right

`Subqueries.lean` models what the relation handler does with a select or none, for a single, a composite, and no primary key, and proves that a select or a single key gives a subquery and that a composite key with no select raises.
Its checker holds each key of a model's written `query_attributes` to an arm of `::ActiveRecord::_Subquery`, and the relation of a model with the implicit id to the marker.
It proves that an accepted key takes a relation, and that a key without the arm is refused.

## What it assumes

- No code registers another predicate handler for a relation.
- A model whose table has the implicit id column does not set another primary key outside its class body.

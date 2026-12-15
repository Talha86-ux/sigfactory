# Joined relations

`joins`, `left_joins`, and `left_outer_joins` on a model, its relation, and its collection take the model's associations by name. An inner join keeps the model's query: it drops a row whose other table is missing. A left join on an association whose other model has a table and a typed id gives the relation after a left join (`_Left`), where a pluck of the other table's id may be nil. A left join on any other form answers untyped, because the other table's columns may be NULL. Several associations at once and a Hash of nested ones join the same way, and a join by SQL keeps the model's query.

`includes` takes the associations the model declares, and several of all of them, nested ones in a Hash too, and keeps the model's query. `distinct` keeps the relation.

A collection takes the class's joins, and the other query methods (`includes`, `eager_load`, `preload`, `group`, `regroup`, `reorder`, `reselect`) untyped, each only where the conformance saw it give a relation of the collection's model on a has_many and on a through collection.

## What it stands on

- `activerecord`: `QueryMethods#joins`, `#left_outer_joins` and its alias `left_joins`, `#includes`, and `#distinct`.
- `joined_relations_conformance.rb` joins on tables of its own in memory: an inner join drops a row whose parent is gone, a left join keeps it with the parent's id NULL, a join by SQL and `distinct` keep the model, and each query method on a has_many and a through collection gives a relation of the collection's model.

## Boundary

- Runs at `model_members` and writes the `:joins`, `:includes`, `:distinct`, and `:query_methods` slots of each sheet: the class (unless the model defines a join method on its class), the relation, the collection, and the relation after a left join. It says the left join's arms on the sheet (`left_arms`): the stage writes `_Left` where there are any, and [column plucks](../column_plucks/README.md) reads them for its pluck.
- `JoinedRelations.lean` decides that the overloads of each join method on the class, the relation, and the collection, and of `includes` on the relation, are the ones the rule writes for the model's associations (`joinsWritten`, `includesWritten`).

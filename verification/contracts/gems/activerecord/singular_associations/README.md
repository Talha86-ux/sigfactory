# Singular associations

A model that says `has_one :name`, with no option or only a literal `class_name:`, and with no scope or only an order by the target's columns (`-> { order(placed_at: :desc) }`), reads the one record of the other model that holds its key, or nil (`::Order?`). A has_one with any other option, a scope of another kind, an order by a column the target does not have, or a target that the owner's namespace or class body names another way stays as the scan left it.

The reader of a `belongs_to` is not this contract's: the scan types it, and [saved belongs_to readers](../saved_belongs_to_readers/README.md) narrows it on a saved record.

## What it stands on

- `activerecord`: `has_one` builds a `HasOneReflection`, whose association is a `HasOneAssociation`, and `SingularAssociation#reader` takes the first record of the association's scope.
- `singular_associations_conformance.rb` reads a has_one ordered by a column on tables of its own in memory: an owner with no row reads nil, an owner reads its first row in the scope's order and not the last one inserted, and another owner reads its own.

## Boundary

- Runs on the scan, after the [association extensions](../association_extensions/README.md) and before the through associations and the schema render. It gives the scan's has_one readers their types (`reader.gives`) and declares nothing beside them.
- `SingularAssociations.lean` holds that the row the reader takes holds the owner's key and is of the target (`first_related_preserves_owner_and_model`), and that with no such row the reader is nil (`first_related_empty`).

# Through associations

A model that says `has_many :items, through: :orders`, with nothing else, where `orders` is a direct `has_many` of the model and `items` a direct `has_many` of the order, reads the items of its own orders through an interface of its own, `::Account::_ItemsThrough`, whose rows are the items. Both links are ones the model queries read as collections: no block, no extension, and no `through:` of their own. When the bridge model has another association that Active Record could take for the source (`has_one :item` beside `has_many :items`), the reader stays without a type.

## What it writes

It runs on the scan, after the singular associations and before the schema render. It gives the reader its type (`reader.gives`) with the target and the bridge as facts, and declares the interface with the target's readers. Its report, `rows`, lists each through association with its owner, bridge, target, and foreign keys. What the relations of the collection give is the [through collections](../through_collections/README.md) contract, after the model queries wrote their interfaces.

## What it stands on

- `activerecord`: `Reflection` finds the through reflection on the owner and the source reflection on the bridge's class, by the association's name or its singular; `ThroughAssociation` refuses a write when the source is not a belongs_to; `HasManyThroughAssociation` is the collection of a has_many through and saves the bridge record of a write. It reads the through and source reflections at run time, which the contract guards: it reads both links in the model files.
- `through_associations_conformance.rb` reads through an association on tables of its own in memory: an owner with no bridge rows reads nothing, an owner reads only the rows of its own bridge rows, a filtered query keeps the target's model, `create!` raises and writes nothing, and `delete_all` on a query deletes the rows it selects and gives their count.

## Why it is right

[ThroughAssociations.lean](ThroughAssociations.lean) holds that a row the collection selects is of the target's model and hangs from a bridge row of the owner (`through_row_preserves_links`). `certify` checks that the reader gives the interface and that its rows are the target's, and states the theorem for each through association.

## What it assumes

- Conventional inflection and foreign keys.
- Direct, unambiguous source and intermediate associations.
- Ordinary Active Record query and association dispatch.

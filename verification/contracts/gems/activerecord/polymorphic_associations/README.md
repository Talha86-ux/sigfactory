# Polymorphic associations

A model that says `belongs_to :subject, polymorphic: true`, with nothing else, over an integer `subject_id` and a string `subject_type`, reads the subject as some record or nil (`::ActiveRecord::Base?`): the type column can name any model. A model that says `has_many :notes, as: :subject`, where one model's table is `notes` and that model has such a belongs_to, reads the notes through an interface of its own whose rows are that model's. An owner whose id is not an integer gets no reader: its key may not be the number the integer column stores.

## What it stands on

- `activerecord`: `BelongsToPolymorphicAssociation` reads the type column and finds the class by its name, and writes the record's polymorphic name on assignment; `AssociationScope` selects the inverse rows by the owner's polymorphic name; `Inheritance` stores the base class's name and resolves a name to a class (`polymorphic_class_for`). It reads the stored `type` at run time.
- `polymorphic_associations_conformance.rb` stores notes on tables of its own in memory: two owners with the same numeric key read their own notes, a subclass stores its base class's tag, a missing owner reads nil, an unknown tag raises, and an owner whose id is a value of its own does not find its notes through the integer key.

## Boundary

- Runs on the scan, after the through association contract and before the schema render. It gives the scan's readers their types (`reader.gives`) or leaves them (`reader.stays_left`), and declares the interface of each inverse collection.
- `PolymorphicAssociations.lean` holds that the rows an inverse selects carry the owner's tag and key (`polymorphic_row_preserves_tag_and_key`), and that a key with no encoding matches no row (`missing_encoded_key_matches_no_row`).

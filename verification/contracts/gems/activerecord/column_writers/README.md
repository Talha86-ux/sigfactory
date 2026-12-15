# Column writers

A model's generated column writer (`column=`) takes and returns the type of its `create_attributes` field, where `Model.new` is typed or a booted copy of the application lists the writers defined above Active Record.

## What it stands on

- `activemodel`: `ActiveModel::AttributeAssignment#assign_attributes` dispatches each key of a hash through `public_send(:"#{k}=", v)`.
- `column_writers_conformance.rb` runs generated writers on an in-memory Active Record table, checks that each writer returns the assigned value and matches hash assignment through `Model.new`, and compares its results against `ColumnWriters.lean`.
- `models/writer_conformance.rb` (shared with `PortableSchema`, `PortableLibrarySurface`, `saved_belongs_to_readers`, and `unsaved_callbacks`) supplies the booted list of writers defined above Active Record when `Model.new` is not typed.

## Boundary

- Runs at `model_members` and writes each writer to the `:writers` slot of the model's sheet, recording `writers` and `writers_booted` on `sheet.facts` for `attribute_index` (which runs `after "column_writers"`).
- Leaves out columns whose writer is defined by the model's class body or listed by the booted copy, as well as enums and aliases.
- Leaves out all writers for a model when neither `class_construct` nor a booted copy without `method_missing` holds.
- `ColumnWriters.lean` proves `assign_one`, `assign_append`, `unguarded_allows_no_writers`, `missing_writer_refused`, and `verified_writer_present`, and `certify` checks every written writer on every model against its `create_attributes` type under the guard.

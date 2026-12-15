# Column writers

A model's generated column writer (`column=`) takes the type of its `create_attributes` field and returns the value it was handed, where `Model.new` is typed or a booted copy of the application lists the writers defined above Active Record.

## What it stands on

- `activemodel`: `ActiveModel::AttributeAssignment#assign_attributes` dispatches each key of a hash through `public_send(:"#{k}=", v)`.
- `column_writers_conformance.rb` calls generated writers with `public_send`, as `assign_attributes` does, on an in-memory Active Record table. For each case of `ColumnWriters.lean` it compares what the writer returned, what the column holds after it (with `inspect`, so nil is not the empty string, and nil over a filled column clears it), and whether the record matches one built through `Model.new` with the key in the hash. `column_writer_calls.rb` holds the cases and the call, and its test holds them to the model on made-up writers. An assignment expression would observe nothing here: Ruby gives the assigned value whatever the writer returns.
- `models/writer_conformance.rb` (shared with `PortableSchema`, `PortableLibrarySurface`, `saved_belongs_to_readers`, and `unsaved_callbacks`) supplies the booted list of writers defined above Active Record when `Model.new` is not typed.

## Boundary

- Runs at `model_members` and writes each writer to the `:writers` slot of the model's sheet, recording `writers` and `writers_booted` on `sheet.facts` for `attribute_index` (which runs `after "column_writers"`).
- Leaves out columns whose writer is defined by the model's class body or listed by the booted copy, as well as enums and aliases.
- Leaves out all writers for a model when neither `class_construct` nor a booted copy without `method_missing` holds.
- `ColumnWriters.lean` proves `assign_one`, `assign_append`, `writer_returns_its_value`, `unguarded_allows_no_writers`, `missing_writer_refused`, and `verified_writer_present`, and `certify` checks every written writer on every model against its `create_attributes` type under the guard.

## What the uses observe

The checker types `record.count = 1` as its right side, as Ruby gives it. So the uses in `examples` observe what the writer takes, and pass against a writer declared to return another type. The returned half of the signature is reached only by a call that names the writer, such as `public_send`, which the checker types untyped. The conformance observes that half.

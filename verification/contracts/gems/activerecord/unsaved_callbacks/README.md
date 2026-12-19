# Unsaved callbacks

The code that can run on a record whose row is not written yet.

## What it says

It writes no signature. It names the code that can run while a record's row does not exist yet, or holds other values than the record:

- each callback of the validate chain, before and after validation, before and around save, create, and update, and after initialize, as a method of the record or a block of the application's code, and each condition (`if:`, `unless:`) of such a callback;
- each writer (`name=`) that the model's own code defines, and `initialize`;
- each method that those reach through calls with no receiver or with `self`, where the booted copy says the application's code defines it.

The callbacks and the place of each method come from a booted copy of the application (`models/writer_conformance.rb`), because a concern, a parent class, or a gem can add a callback that the model's text does not show. A run with no booted copy says nothing.

Its report has `chains`, the chains and kinds its conformance saw run before the write, and `reached`, one row per def or block with its owner, path, first and last line, and `through`, the names that lead to it, such as `validate > check_weight > label`. The pipeline makes the checker read self in that code as a record that may not be saved yet, and lists the errors that only that type gives as `unsaved` ("The saved world" in [the layout](../../../README.md)).

## What it stands on

- The marker lines of the save: `Validations#save` and `#save!` run `perform_validations` before the save goes on; `ActiveModel::Validations#valid?` and `#run_validations!` run the validate chain, and `Validations::Callbacks#run_validations!` runs the validation chain around it; `Callbacks#create_or_update`, `#_create_record`, and `#_update_record` run the save, create, and update chains around `Persistence#create_or_update`, `#_create_record`, and `#_update_record`, which write the row.
- The marker lines of `Core#initialize` and `#init_with_attributes`, which run the initialize callbacks on a record from `new` and on a loaded one.
- `unsaved_callbacks_conformance.rb` runs in the bundle the conformances share, on a table of its own in memory, with a callback of each kind that writes down whether the record is new and what the table holds for it. It sees that the callbacks before the write of a new record see no row, that those of an update see the values from before, that the callbacks after the write see the row, and that the initialize callbacks run on a loaded record too. It hands over the chains and kinds that ran before the write.
- The contract says nothing when the conformance did not run, ran on other files, or when a marker line does not stand.

## Why it is right

The lines above write the row only inside the save, create, and update chains, after the validation; so each callback before that point, and each method it calls, runs while the row holds no values or older ones. The test of [the walk](../../../unsaved_code_test.rb) holds each kind of root and a method that nothing reaches.

## What Lean proves

`UnsavedCallbacks.lean` models `new` and then `save`, and `save` on a loaded record, as the steps the marker lines run, with the write of the row among them.

- `early_runs_before_the_write`: for every app, each callback the contract names, when it runs in a save, runs before the write.
- `every_step_before_the_write_is_an_early_hook`: every step before the write is one of those callbacks, so the walk starts from every root that sees the row unwritten.
- `after_runs_after_the_write`: the after callbacks of save, create, and update run after the write.
- `agrees_sound`: the checker that `certify` asks about one run holds that the chains the conformance saw run before the write are exactly those of the model.

## What it assumes

- A call on self reaches the method that the booted copy says the model defines. Code that sends a computed name, or a method that a module adds after the boot, is not followed.
- A callback whose filter is another object, such as a validator, runs its own code with the record as an argument. The walk does not follow it.
- The initialize callbacks also run on a loaded record, and a save with `validate: false` runs no validation. So the walk names more code than runs before a write, never less.

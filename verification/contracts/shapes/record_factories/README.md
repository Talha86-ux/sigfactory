# Record factories

A model's zero-argument class method that binds `Model.create!` to a local, writes only known child associations on it, and returns that local.

## What it writes

It is a contract of the model queries ([the form](../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts members on the sheet of each model, and the model query stage writes the sheets.

For each factory it types, with the name `open` on model `Parcel`:

- `def self.open: () -> ::Parcel` on the model class.

It types a class method when all of this is so:

- The method is defined once on `self`, with no parameters and a plain identifier name, and the class defines neither `self.create!` nor `self.new` nor a nested class, module, or constant with its own name.
- Its body has 2 or 3 statements: an assignment of `Model.create!(...)` to a local variable, zero or one `local.<association>.create!(...)` call, and a final read of that same local variable.
- Every keyword argument in `create!` is a literal scalar or a bare zero-argument call, and its key is in the model's write keys (or, for the child association, in the target model's attributes for a safe `has_many` collection).

Its report, `models`, lists each model with a factory and each factory with its name, line, keys, child writes, and local binding.

## What it stands on

- It is a shape rule about the application's own code. It stands on no marker lines of its own; the model query stage already verifies Active Record's `create!` and `has_many` collection `create!` before it hands the sheets on.
- `record_factories_conformance.rb` runs in the bundle the conformances share, on tables of its own in memory. It checks that a sample factory returns the created record, creates its child association row, and raises when the child write violates a NOT NULL constraint.

## Why it is right

[`RecordFactories.lean`](RecordFactories.lean) models a factory's normal completion and association failure, and proves a checker: a model passes only when every factory the contract found is declared as a zero-argument singleton method returning the model, and a factory left out of the signatures does not pass.
`certify` reads the singleton overloads of each factory from the written signatures and lets Lean decide the check.
`examples` checks the first factory in use and refuses a wrong return type.

## What it assumes

- Ordinary Active Record `create!` and `has_many` collection `create!`.
- No later override of the factory method, `create!`, or `new`.
- The returned record does not establish that no outer transaction rolled back, and a failing child write can leave a partially persisted parent outside a transaction.

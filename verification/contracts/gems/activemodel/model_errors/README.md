# Model errors

What a model or an Active Model object reads from its errors: `record.errors.add(:name, :blank)`, `record.errors.full_messages`, `errors.empty?`.

## What it writes

- A class or module that includes `ActiveModel::Validations` gets `errors`, which gives `ActiveModel::Errors`. It is never nil.
- The pipeline writes the method only where its signatures declare `ActiveModel::Validations`. The methods of `ActiveModel::Errors` keep the types the signatures already give them.

## What the gem ships

The type is the one the gem ships (`gives`), for `ActiveModel::Validations#errors`. It stands on the three methods of Active Model that read or write `@errors`:

- `errors`: `@errors ||= Errors.new(self)`. `Errors` is `ActiveModel::Errors` by the lexical scope.
- `initialize_dup`: `@errors = nil`, so a dup builds errors of its own on its first read.
- `init_internals`: `@errors = nil`, which Active Record runs when it makes a record, new or read from a row. `reload` does not run it and keeps the errors object.

Both writers put nil there, so the next read of `errors` builds a new `ActiveModel::Errors`. A model that defines `errors` itself declares it in its own skeleton, which hides the module's. A file of the application that writes `@errors` itself keeps the method untyped.

## What it stands on

- The marker lines of `stands_on` in the locked Active Model: the three bodies above.
- `model_errors_conformance.rb` runs on the booted application. It reads `errors` on a plain object that includes `ActiveModel::Validations`, on a new record, on a dup and on its original, and on a record after `reload`. It sees that a second read gives the same object and that a dup's errors are empty and its own. The contract writes only when the gems give the answers in `SEEN`.

## What it assumes

- Only the library writes a record's `@errors`.

The contract has no Lean model: the type it writes is one class name, which the conformance sees on each kind of object.

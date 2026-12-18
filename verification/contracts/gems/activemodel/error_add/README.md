# Error add

`ActiveModel::Errors#add` gives the `ActiveModel::Error` that it appended: `errors.add(:label, :blank)`.

## What the gem writes

- `ActiveModel::Errors#add` returns `::ActiveModel::Error`. The parameters stay as the skeleton writes them.

## What it stands on

- The body makes the error with `Error.new`, raises it with `strict:`, appends it to `@errors`, and ends with it.
- `error_add_conformance.rb` adds errors with the attribute alone, with a type, with a message, and with `strict:`, and sees the class of each result and that it is the last error held.

## What it assumes

- No code of the app reopens `ActiveModel::Errors` to define `add`. The gem withholds the type where the booted app shows another def.

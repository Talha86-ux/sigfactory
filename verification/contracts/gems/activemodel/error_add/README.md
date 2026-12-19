# Error add

`ActiveModel::Errors#add` gives the `ActiveModel::Error` that it appended: `errors.add(:label, :blank)`.

## What the gem writes

- `ActiveModel::Errors#add` returns `::ActiveModel::Error`. The parameters stay as the skeleton writes them.

## What it stands on

- The body makes the error with `Error.new`, raises it with `strict:`, appends it to `@errors`, and ends with it.
- `error_add_conformance.rb` adds errors with the attribute alone, with a type, with a message, and with `strict:`, and sees the class of each result and that it is the last error held.

## What it assumes

- No code of the app reopens `ActiveModel::Errors` to define `add`. The gem withholds the type where the booted app shows another def.

## What Lean proves

`ErrorAdd.lean` models the body the type stands on: `add` makes one error with `Error.new`, raises with `strict:`, and else appends that error and ends with it.

- `gives_what_it_appended`: for every app, a call that returns gives the very error `Error.new` made, which is now the last error held, so it gives an `ActiveModel::Error` whatever its arguments.
- `strict_raises` and `plain_returns`: a call with `strict:` raises, and one without returns.
- `agrees_sound`: the checker that `certify` asks about one run holds the class of each result the conformance saw to the class `Error.new` makes and to the class the type the gem ships returns.

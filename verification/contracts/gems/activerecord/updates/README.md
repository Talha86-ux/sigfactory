# Updates

`update` and `update!` called with a set of literal keywords, and `Time.current`.

## What it writes

- `Time.current` gives `(::Time | ::ActiveSupport::TimeWithZone)`.
- For each model, each keyword set that the checked files call `update` or `update!` with, and that the model supports: `def update: (key: Type, ...) -> bool?` and `def update!: (key: Type, ...) -> true?`, one overload a set. A key takes its column's input type, nil too unless the column is required. A column the schema reader leaves untyped still names its key, with an `untyped` value.
- A datetime column also takes `::DateTime` where the conformance saw a DateTime written and read back as the same instant; then `class ::DateTime < ::Date` is declared too. A false fact is no error: the contract leaves `::DateTime` out.
- A model whose own file, or a module its class includes by name, calls `update` or `update!` on self with a hash or a splat gets no keyword sets.

Its report, `calls` and `signatures`, lists each call site and each overload it wrote.

## What it stands on

- The marker lines of Active Record's `update`, `update!`, and `assign_attributes` in `persistence.rb`, the status of `with_transaction_returning_status` in `transactions.rb`, and Active Support's `Time.current` in `core_ext/time/calculations.rb`.
- `updates_conformance.rb` runs in the bundle the conformances share, with a table of its own in memory. It checks that the methods are the ones of the locked files, runs `update` and `update!` on a valid and an invalid record (true, false, and the raise), runs `Time.current` with and without a zone, and hands the DateTime fact to the contract.
- The contract writes nothing when the conformance did not run, ran on other files, or when a marker line does not stand. The old stage stopped the whole run there.

## Why it is right

[`Updates.lean`](Updates.lean) models six paths of one save with no enclosing transaction, and proves the exact set of normal results: nil, true, and false for `update` alone (`exactRange`). `certify` reads the status type of each written overload of `update` and `update!`, and Lean checks (`statusWritten`) that it admits exactly those results: `bool?` for `update`, `true?` for `update!`. `examples` shows that each overload gives its status and that the status with the nil taken away is refused.

## What it assumes

- The syntax identifies keyword sets only, not the actual receiver.
- Standard setters, validated primitive inputs, and ordinary Rails save behavior.
- No enclosing transaction or application overrides.

# Validations

A model's `validates` with Rails' built-in validators.

## What it writes

It is a contract of the model queries ([the form](../../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts members on the sheet of each model, and the model query stage writes the sheets.

For each call of a model, with the column `label`:

- `validates :label, presence: true, length: { maximum: 8 }` gives the overload `(:label, presence: true, length: { maximum: ::Integer }) -> void` of `def self.validates`.
- `uniqueness: true` gives `uniqueness: true`, and `format: { with: CODE }` gives `format: { with: ::Regexp }`.

So a call with a column or an option that the class body does not use is refused.

It types the calls of a model when all of this is so:

- Each `validates` of the class body, and of the `included do` block of each module the class includes by name, names one nullable string column and has only those options: presence, uniqueness, a literal non-negative maximum length, or a format that is a regular expression literal or a constant of the class that the signatures before declare as `::Regexp`. Each option comes once.
- The class body defines no `self.validates`.

When one call of a model is not such a call, the model gets no overload at all, and `validates` keeps the type that the stages before gave it.

Its report, `models`, lists each model with a validation and each validation with its column, its options, and its line.

## What it stands on

- Lines of methods on the reviewed list: Active Model's `validates` and its call of `validates_with`, the length validator's `validate_each`, the format validator's read of `with:`, the presence validator's error, and Active Record's uniqueness check.
- `validations_conformance.rb` runs in the bundle the conformances share, with a table of its own in memory. It checks that `validates` is the one of the locked file, then validates two columns with all four validators and checks that each refuses its value with the error of its kind, and that a record that meets them all is valid.
- The contract puts nothing on a sheet when the conformance did not run, ran on other files, or when a line does not stand.

## Why it is right

[`Validations.lean`](Validations.lean) says what issues the validators give for a value, and proves a checker: the written overloads of `validates` pass only when each is a call of the class body, on a column whose reader the signatures give as `::String?`, with options the contract types, and each call is written. A call that is left out does not pass.
`certify` reads the overloads of `validates` and the readers of their columns from the written signatures for each model, and Lean decides the check.
`examples` shows the first validation in use: the call as written, and the same options on a column the model does not validate, refused.

## What it assumes

- Built-in validators without conditions or custom messages.
- A validated string column keeps its schema type.

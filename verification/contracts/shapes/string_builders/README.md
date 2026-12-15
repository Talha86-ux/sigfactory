# String builders

A model's zero-argument class method that builds a string from bounded character/integer ranges, `sample` on nonempty arrays, and `join`.

## What it writes

It is a contract of the model queries ([the form](../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts members on the sheet of each model, and the model query stage writes the sheets.

For each string builder it types, with the name `new_code` on model `Parcel`:

- `def self.new_code: () -> ::String` on the model class.

It types a class method when all of this is so:

- The method is defined once on `self`, with no parameters and a plain identifier name.
- Every statement before the last assigns a fresh local variable, and the final expression is a `join` returning a string.
- Each expression is composed only of string literals, inclusive character ranges `("a".."z").to_a`, `map` over inclusive positive integer ranges `(1..n)`, `sample` on an array with a statically positive length, and `join` with no argument or a string literal separator.

Its report, `models`, lists each model with a string builder and each builder with its name, line, and inferred expression tree.

## What it stands on

- It is a shape rule about the application's own code and ordinary Ruby core dispatch (`Range#to_a`, `Range#map`, `Array#sample`, `Array#join`). It stands on no marker lines of any gem, so its conformance needs no plan.
- `string_builders_conformance.rb` runs on CRuby without booting an application. It runs the cases printed by the Lean model: sampling a nonempty alphabet, sampling an empty alphabet, joining an empty array, and nested mapped joins.

## Why it is right

[`StringBuilders.lean`](StringBuilders.lean) defines `inferStringBuild` on the bounded expression tree, proves that sampling an empty alphabet yields `none` while joining an empty array yields `string`, and proves a checker: a model passes only when every builder in the report infers `some .string` and is declared as `() -> ::String`, and a builder left out of the signatures does not pass.
`certify` decodes the singleton overloads from the written signatures and lets Lean decide the check alongside the inferred trees.
`examples` checks the first string builder in use and refuses a wrong return type.

## What it assumes

- Ordinary Ruby core `Range`, `Array#sample`, and `Array#join` dispatch.
- No later override of the builder method.

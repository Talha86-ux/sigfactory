# Attribute index

A record's `[]` attribute lookup and stored-column writers.

## What it writes

It is a contract of the model queries ([the form](../../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts members on the model sheet (`:index` slot of `:model`), and the model query stage writes the sheets.

For each model whose class body does not define `def []`:

- `def []: (:col) -> (type) | ... | (::Symbol | ::String) -> untyped`, with one overload per key in `sheet.pluck` plus each stored column whose reader the model replaced by hand (`reason: "explicit model definition"`).
- `def col=: (type) -> (type)` for each such stored column whose writer is neither defined in the class body nor already emitted by the writers family.

No member emitted by this contract ends in `?`, so it never collides with `predicates` or `dirty` checks.

Its report, `models`, lists each model with its indexed `[column, type]` pairs.

## What it stands on

- No marker lines of `[]` or `read_attribute` are in the stage's shared `MARKERS` today, so this contract declares no `stands_on` and its conformance needs no plan.
- `attribute_index_conformance.rb` runs in the bundle the conformances share, on tables of its own in memory. It runs the cases printed by `AttributeIndex.lean`: reading a column, an alias, an enum, a stored column with an overridden reader, and an unknown key.

## Why it is right

[`AttributeIndex.lean`](AttributeIndex.lean) models `[]` lookup across column, alias, enum, stored, and unknown keys, and proves a checker: a model's `[]` declaration passes only when it ends with `(::Symbol | ::String) -> untyped` and gives every expected column key its expected return type, and a column left out does not pass.
`certify` decodes the written overloads of `[]` from `signature.rbs` and lets Lean decide the check.

## What it assumes

- Ordinary Active Record attribute `[]` lookup and generated attribute writers.
- No custom `[]` override unless defined directly in the model's class body.

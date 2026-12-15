# Column predicates

Active Record's query predicate (`name?`) and four dirty predicates (`name_changed?`, `name_previously_changed?`, `saved_change_to_name?`, `will_save_change_to_name?`) for each column of a model.

## What it writes

It is a contract of the model queries ([the form](../../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts members on the `:predicates` and `:dirty` slots of each model sheet, and the model query stage writes the sheets.

For each column with a plain identifier name:

- `def name?: () -> bool` unless the model defines `name?` itself or an earlier family up to `:predicates` already declared it (such as an enum predicate).
- `def name_changed?: (?from: untyped, ?to: untyped) -> bool`, `def name_previously_changed?: (?from: untyped, ?to: untyped) -> bool`, `def saved_change_to_name?: (?from: untyped, ?to: untyped) -> bool`, and `def will_save_change_to_name?: (?from: untyped, ?to: untyped) -> bool`, each unless the model defines it itself or an earlier family up to `:dirty` already declared it.

Its report, `models`, lists each model with its emitted `predicates` and `dirty` method names.

## What it stands on

- No marker lines for query or dirty attribute predicates are in the stage's shared `MARKERS` today, so this contract declares no `stands_on` and its conformance needs no plan.
- `column_predicates_conformance.rb` runs in the bundle the conformances share, on a table of its own in memory. It runs the cases printed by `ColumnPredicates.lean` and checks `from:` / `to:` options and custom reader dispatch.

## Why it is right

[`ColumnPredicates.lean`](ColumnPredicates.lean) models query and dirty predicate boolean results, and proves a checker: a model passes only when every emitted query predicate is declared as `() -> bool` and every emitted dirty predicate is declared as `(?from: untyped, ?to: untyped) -> bool`, and a missing predicate does not pass.
`certify` decodes the written instance overloads from `signature.rbs` and lets Lean decide the check.
The checker compares each name by a number, the numeral of its UTF-8 bytes, which is one to one with the name (`key_inj`), and Lean proves that it decides the same as the plain lookup by name (`declared_eq_plain`).
The kernel compares two numbers at once and two strings byte by byte, so a model of 60 columns takes about 5 seconds, not 23.

## What it assumes

- Ordinary Active Record query and dirty attribute predicates.
- No custom predicate override unless defined directly in the model's class body.

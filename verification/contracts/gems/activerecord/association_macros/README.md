# Association macros

A model's class body calls `has_many`, `has_one`, `belongs_to`, and `has_and_belongs_to_many`. Each declaration that the association contract of the model query stage typed is written as an overload with its name, its scope lambda on the target's query, its options, and the module its block extends. Every other declaration of the same kind keeps the library's untyped call, so the typed overloads refuse none of them, and its scope lambda reads the target's query where the call names its target plainly and the target has a query interface.

## What it stands on

- The association contract of the model query stage (`PortableModelQueries.association_contract` and `association_declaration`), which decides which declarations are typed and with which options. Its marker lines (the builders' valid options, the association scope's extensions) are the stage's: this contract adds no line of its own.
- `association_macros_conformance.rb` declares associations on tables of its own in memory: a scope lambda of a `has_many` and of a `has_one` runs on the target's relation, a block extends the association, a through declaration reads through its source, and an option the builder does not know raises.

## Boundary

- Runs at `model_members` and writes the `:macros` slot of each sheet. It reads the fact `association_contracts`, which the stage puts on each sheet, and the report's models to find the model a scope lambda runs on.
- A kind with no typed declaration is written only where one of its scope lambdas reads a model that has a query interface.
- `AssociationMacros.lean` proves that a missing declaration is refused and that no untyped overload hides a typed one; `certify` decides `macrosWritten` for each kind of each model, on the overloads read back from the written signatures.

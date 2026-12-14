# Attribute aliases

A model's `alias_attribute` of a string or text column.

## What it writes

It is a contract of the model queries ([the form](../../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts keys and members on the sheet of each model, and the model query stage writes the sheets.

For each alias it types, with the name `remark` and the column `note`:

- `remark` is a key of the hash that `create!` takes, of the hash that `where` takes, and of `pluck`, each with the type the column has in that use.
- `def remark: () -> ::String?` and `def remark=: (::String?) -> void`.
- `def self.alias_attribute: (:remark, :note) -> void`, one overload an alias, so a call with other names is refused.

It types an alias when all of this is so:

- The class body declares the name once, with two literal names that differ.
- The column is a nullable string or text column that nothing normalizes or decodes.
- The class body defines no method of the alias's name or of its writer's, and no column or association has the name.
- No record answers the name before the alias: the conformance hands over the instance methods of Active Record's base class and of the base class of the application's models.

The keys that the stage puts on the sheet after this contract leave a name that an alias took.

Its report, `models`, lists each model with an alias and each alias with its column and its line.

## What it stands on

- Lines of methods on the reviewed list: Active Record's `alias_attribute` in `attribute_methods.rb`, the lookup of the alias table for the keys of `where` and of `pluck` in `relation/query_methods.rb`, Active Model's write of the alias table in `attribute_methods.rb`, and the setter call of `assign_attributes` in `attribute_assignment.rb`.
- `attribute_aliases_conformance.rb` runs in the bundle the conformances share, with a table of its own in memory. It checks that `alias_attribute` is the one of the locked file, then creates a record through the alias, reads it, writes it, queries by it, plucks by it from SQL and from loaded rows, and does the same with nil.
- The contract puts nothing on a sheet when the conformance did not run, ran on other files, or when a line does not stand. The models then get their other keys and members as before.

## Why it is right

[`AttributeAliases.lean`](AttributeAliases.lean) says that Active Record resolves an alias to its column before it reads, writes, or queries, and proves a checker: a use passes only when the signatures type the column and give the alias the same type, and a use that leaves the alias out does not pass.
`certify` reads the written signatures for each alias and each use (the reader, `create!`, `where`, `pluck`), and Lean decides the check for each. It also compares the overloads of `alias_attribute` with the report.
`examples` shows the first alias in use: its reader and writer, a hash for `create!`, and a query with a pluck, with a wrong value and a wrong result refused.

## What it assumes

- The alias table at run time holds the aliases that the class body declares. An alias that a mixin or a later call adds is not typed.
- Ordinary Active Record attribute methods and alias lookup, with no later override of the alias's reader or writer.

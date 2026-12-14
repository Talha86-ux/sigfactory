# Constants

A constant of a model bound to a literal, or to a frozen array or hash of one kind of literal, is declared with that type.

## What it writes

- For each constant that a model's class body binds with `NAME = value`, where the model is defined in one file: `::Model::NAME: Type`.
- The type is the literal's class (`::Integer`, `::Float`, `::Regexp`, `bool`, `nil`, `::String`, `::Symbol`), `::Array[T]` for a frozen array of one kind of literal, or `::Hash[K, V]` for a frozen hash of one kind of key and one kind of value.
- A constant bound to any other value, such as `10.minutes` or an unfrozen array, is declared `untyped`: other code still reads the name.
- A constant that the checked files may write again, or whose visibility they may change, gets no line. The contract counts every constant write, `const_set`, `remove_const`, `autoload`, and `private_constant` by name alone, and gives up on every constant when one of those calls names a constant it cannot read.
- The report lists each constant with its place, its type or the reason it has none.

## What it stands on

It reads the checked files only, and stands on no gem.
`constants_conformance.rb` runs the steps of the Lean model on CRuby: appending to a frozen and an unfrozen array, editing a string element in place, and binding the constant again.

## Why it is right

`Constants.lean` models a binding of a frozen or unfrozen array of strings and integers.
`frozen_keeps_element_kinds` proves that a step that does not rebind a frozen binding keeps the kind of each element, `edit_keeps_kind` that an edit in place keeps the kind of a string, and `rebind_changes_kind` that binding the constant again can change the kinds, which is why a constant written elsewhere gets no type.
The signature names the element classes and lets the values vary.

There is no certificate: the model has no checker that takes one written row, so Lean has nothing to decide on a run.

## What it assumes

- Literals and `freeze` behave as Ruby defines them.
- No code outside the checked files writes the constant, and no monkey patch changes it.
- A container's elements have nominal types; the signature says nothing of fixed lengths or values.

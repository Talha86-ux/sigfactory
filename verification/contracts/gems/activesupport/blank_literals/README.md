# Blank literals

`blank?` and `present?` of `nil`, `false`, and `true`: `name.present? ? name.size : 0`.

## What it writes

- `NilClass#blank?` and `FalseClass#blank?` give `true`, and their `present?` gives `false`.
- `TrueClass#blank?` gives `false`, and its `present?` gives `true`.

These are literal types, not `bool`. Steep and scarp drop nil from a value after `x.present?` or `x.blank?` only when the type of nil's method is the literal. The `bool` of `Object#blank?` and `present?` comes from the core extension contract, which runs first.

The gem ships the six types (see "What the gem ships" in `../../../README.md`). It withholds one in an application where Ruby does not find the method in `blank.rb` of Active Support, as when the application defines it again, with the reason in `sigfactory untyped`.

## What it stands on

- The six bodies in `lib/active_support/core_ext/object/blank.rb`, each one literal, by a marker in each.
- `blank_literals_conformance.rb` runs on the bundle's own Active Support. It notes what each method gives and the file Ruby names for it, and checks that each method is the class's own and takes no argument.
- The contract writes nothing when the conformance did not run, and stops the run when it saw other values than the signatures say.

## Why it is right

Each body is one literal and reads nothing, so the reviewed body is the proof.

## What Lean proves

`BlankLiterals.lean` models the six literal bodies, each with a receiver it does not read.

- `blank_is_its_literal` and `present_is_its_literal`: for every app, each method gives the same value whatever the receiver.
- `present_is_not_blank` and `only_true_is_present`: present? is the negation of blank?, and only true is present.
- `agrees_sound`: the checker that `certify` asks about one run holds what each call gave to its body, and each written return to that body's literal type.

## What it assumes

- No file of the application defines these methods again. The gem checks this where it ships the types: it asks the booted application where each method is defined.

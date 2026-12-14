# Readers initialized by parallel assignment

A plain class of the application whose constructor takes one array and sets its instance variables at once from a private helper: `@caption, @empty = describe(items)`.
The contract types the constructor, the helper's tuple, and each reader of a slot.

## What it writes

- The class is in `app/` or `lib/`, defined in one place, with no superclass, and its body holds only `def`s, `attr_reader`, and a bare `private`. No signature so far declares it, and RBS's core declares no class or constant of that name.
- Each call `Owner.new([...])` in the checked files gives one array of one scalar type, and all of them the same type. That type is the input: `::Array[::String]`.
- `initialize` takes one parameter and is one parallel assignment of instance variables, with no splat, from a call of a private helper with that parameter.
- Each normal exit of the helper, its last expression and each `return`, is a tuple of the same known types, as many as the slots. An element is a literal scalar, an interpolated string, a `join` of a local array set once, or an `if` whose two arms give one type. A helper with `rescue`, `ensure`, a nested `def`, or a lambda stays unread.
- No other code in the class writes a slot, and nothing calls `instance_variable_set` or `remove_instance_variable`.
- A reader is an `attr_reader` before `private`, or a public method with no parameter whose body reads one slot.

It writes each slot's type, `initialize: (input) -> void`, each reader with its slot's type, and the private helper with its tuple.
Its report, `rows`, lists each class with its helper, slots, readers, exits, and the calls that gave the input. The tally, numeric, and format stages after it read those rows, an empty list too.

## What it stands on

It stands on no gem: the rule is Ruby's own parallel assignment.
`objects_conformance.rb` runs the cases that `Objects.lean` prints on CRuby: a tuple shorter than the slots, one that matches, a longer one, and one of other types. Each builds an object of the shape above and reads its three slots back.

## Why it is right

`Objects.lean` gives the slots that parallel assignment stores from a returned tuple (`stored`): the first values in order, nil for each missing one, and nothing for the rest.
`checkReader` takes one exit as the read of the helper found it, the helper's tuple as the written RBS declares it, the reader's slot, and the reader's type as the written RBS declares it. It accepts when the exit is the declared tuple and the stored value at that slot is the declared type. `checkReader_sound` proves that then the reader gives that type.

`certify` in `objects.rb` asks `checkReader` once for each reader on each exit.
`objects_certificate_test.rb` shows that Lean refuses a reader written with another type, a helper written with another tuple, and a shorter exit.

## What it assumes

- Ruby's parallel assignment and method dispatch work as CRuby's do.
- No code outside the class sets the instance variables that its readers read.

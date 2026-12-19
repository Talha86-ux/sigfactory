# Virtual attributes

An attribute that a model declares with no column: `attribute :tally, :integer`.

## What it says

For each such attribute it puts a reader and a writer on the model's sheet (`page.models`), and the model query stage writes them into the model's class:

```rbs
def tally: () -> ::Integer?
def tally=: (::Integer?) -> void
```

The kinds are integer (`::Integer?`), string (`::String?`), and boolean (`bool?`). The reader keeps the nil also with a `default:`, because the code can assign nil, and a cast gives nil for a value it cannot read.

It leaves out:

- a name that is a column or an association, one the class body defines as a method (`name` or `name=`), and one that a record answers already;
- a name that the class body declares twice, or names in another macro, such as `normalizes` or `serialize`, which puts its own type around the attribute's;
- a type that is no literal Symbol, a kind its conformance did not see cast, and an option other than `default:`.

Its report, `models` and `kinds`, lists each attribute it typed, with its line, and the kinds that stood.

## What it stands on

- `AttributeRegistration::ClassMethods#attribute` resolves a Symbol type by its name, and Active Record's `resolve_type_name` looks it up for the model's adapter.
- `Attribute::FromUser#type_cast` reads an assigned value as the type's `cast`, and `Type::Value#cast` gives nil only for nil.
- The casts of the integer, string, and boolean types give an Integer, a String, or true or false, or nil.
- `virtual_attributes_conformance.rb` runs in the bundle the conformances share, on a table of its own in memory. It declares an attribute of each kind, and sees that a record from `new` gives nil or the default, that each write gives the cast or nil, and that a loaded record gives nil again. It hands over the kinds that cast so, and the names that a record answers before any attribute.
- The contract says nothing when the conformance did not run, ran on other files, or when a marker line does not stand.

## Why it is right

The reader gives what the type's cast gives, and the casts above give a value of the kind's class or nil. Its examples hold the reader's type and refuse a write of another type.

## What Lean proves

`VirtualAttributes.lean` models the three casts on what they read of a written value: whether it is nil, a String and whether it is empty, and the class its own `to_i` and `to_s` give.

- `cast_is_the_kind_or_nil`: for every app and every written value whose `to_i` and `to_s` are Ruby's own, each kind's cast gives a value of the kind's class or nil.
- `boolean_is_bool_or_nil_for_every_value`: the boolean cast gives true, false, or nil for any value at all.
- `an_own_to_i_breaks_the_integer_reader`: an object whose own `to_i` gives another class makes the integer reader give that class, which is why the contract assumes Ruby's own `to_i` and `to_s`.
- `agrees_sound`: the checker that `certify` asks about one run holds each typed attribute's reader to its kind's class, with nil.

## What it assumes

- The type that the adapter registers under the name casts as Active Model's type of that name. MySQL's adapters register their own string type, which is Active Model's string type with other texts for true and false.
- The class body declares the attribute once, and no other macro of the class body names it.
- A value written to an integer or string attribute has Ruby's own `to_i` and `to_s`. An object whose own `to_i` gives another class makes the reader give that class, and only code the checker does not type can write one.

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

The reader gives what the type's cast gives, and the casts above give a value of the kind's class or nil. No Lean model is about this rule: the contract has no `certify`. Its examples hold the reader's type and refuse a write of another type.

## What it assumes

- The type that the adapter registers under the name casts as Active Model's type of that name. MySQL's adapters register their own string type, which is Active Model's string type with other texts for true and false.
- The class body declares the attribute once, and no other macro of the class body names it.

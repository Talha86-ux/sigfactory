# Typed store declarations

This contract checks what a store block receives and what each declaration returns.
It leaves the value a record stores and the result of the outer call untyped.

The model passes its block to the builder. The builder yields itself once.
The block keeps the caller's self. The string, boolean and integer methods put
a new field into the builder's hash. The assignment returns that field.

The conformance loads the locked archives and declares a store on an invented model.
It checks the block receiver, the argument and the identity of each field.
The gem checks the live methods before using the types. Each declaration
must come from the same statement, including its block body, and have
the same parameters. A missing or replaced method gets no type from this rule.
No field name supplies a type for a stored value.

## What Lean proves

`StoreFields.lean` models the bodies the types stand on: `typed_store` builds the builder, whose `initialize` yields itself, and each declaration is the assignment `@fields[name] = Field.new(name, type, options)`, which gives the value it assigns.

- `block_gets_the_builder`: for every app, the store block gets the builder `typed_store` made.
- `declaration_gives_its_field`: a declaration gives the Field it made, keeps it at its name, and the field's type is the method that declared it, for any name and options.
- `agrees_sound`: the checker that `certify` asks about one run holds what the conformance saw to the model, and the types the gem ships to the builder's class and the Field class.

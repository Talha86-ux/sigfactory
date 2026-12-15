# Enum members

A model that says `enum :name, mapping` over a string or integer column, with labels that are plain names and codes that are plain words or integers, reads the label or nil (`("ready" | "packed")?`), takes a label, its symbol, a stored code, or nil, and declares the `enum` call itself (`def self.enum: (:name, mapping) -> void`). Several enums of one model are overloads of one `self.enum`. A model that defines `enum` on its class, or a column that the model configures another way (`attribute`, `serialize`, `store`, its own reader or writer), has no enum here.

## What it stands on

- `activerecord`: `Enum#enum` maps each label to its code, the enum type reads a stored value as the first label that has its code and takes a label or a code, and refuses any other value.
- `activemodel`: `Type::Integer` serializes an integer enum's code and takes no string that is not a number.
- `enum_members_conformance.rb` stores enums of both storages on tables of its own in memory: a label goes in as its code and comes back as the label, a stored value that no label has reads nil, two labels with one code read back as the first, an assigned label stays on the record until it is read again, and a label, its symbol, a code, and nil are taken while any other symbol or code is refused.

## Boundary

- Runs at `model_members` and writes the `:enums` slot of each sheet. The enums themselves are facts the stage finds before the families (`models/portable_enum.rb`), because the column writers and the query keys read them too. [Column predicates](../column_predicates/README.md) run after this contract, so a predicate an enum declares is not declared twice.
- `EnumMembers.lean` holds that every stored value reads a label the reader declares or nil (`covered`), and decides that each code reads back the first label that has it (`readsBack`).

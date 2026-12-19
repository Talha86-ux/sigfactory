# Delegated types

What a model with `delegated_type` reads of its delegate: `entry.message?`, `entry.message&.subject`.

## What it writes

- For each class that a `delegated_type` line lists, the model gets `<singular>?`, which gives `bool`, and `<singular>`, which gives that class or nil. `<singular>` is the name Active Record makes: `type.tableize.tr("/", "_").singularize`, so `Bundles::Envelope` gives `bundles_envelope`.
- The role's own reader (`entry.entryable`) stays untyped. Active Record does not hold the type column to the list: a row whose type names another class gives a record of that class.
- The scopes, `<role>_class`, `<role>_name`, `build_<role>`, and `<singular>_id` are not typed by this contract.

## What the gem ships

The two types are the ones the gem ships (`gives`), as templates of the expansion `delegated_types`. Reflect fills one row for each model, listed class, and singular that the booted application holds, and the gem types a method only where `define_delegated_type_methods` made it. A model that defines the method again with a def of its own keeps it untyped.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record: `delegated_type` is a polymorphic `belongs_to` and a call of `define_delegated_type_methods`, which makes for each listed name a predicate that compares the type column with the name, and a reader that calls the association reader only when the predicate holds. The association reader finds the class by `polymorphic_class_for` of the name the column holds.
- The lists come from the gem's own reader, Reflect's `delegated_types` expansion, which `verification/pipeline/app_facts.rb` runs once in the booted application of the run (`page.app_facts`), so the pipeline and the gem read them the same way. It reads `<role>_types`, which `define_delegated_type_methods` defines on the model itself.
- `delegated_types_conformance.rb` runs in the shop. The shop makes tables of its own in memory, a model with `delegated_type` over two listed classes, one of them in a module, a subclass of a listed class, and a class outside the list, stores a delegate of each kind and one with none, and notes what each predicate and reader gave. It sees the singular of each name, that a subclass stores the name of its base class and still answers the predicate of that base, and that a class outside the list makes every predicate false. The contract writes only when the answers are the ones in `SEEN`.

## What it assumes

- A record's `<role>_type` and `<role>` are the column reader and the association reader that Active Record makes. No file of the app defines them again.
- No model with `delegated_type` sets `store_full_class_name` to false, so the column holds the full name of the class.

## What Lean proves

`DelegatedTypes.lean` models the methods the types stand on: for each listed name, the predicate compares the type column with the name, and the reader calls the role's reader only when the predicate holds; the role's reader gives a record of the class the stored name finds, or of a subclass of it.

- `predicate_holds_iff`: for every app, the predicate is a bool, true exactly when the column holds the listed name.
- `reader_nil_otherwise`: the reader gives nil unless the column holds the listed name.
- `reader_gives_listed`: what the reader gives is of the listed class or a subclass of it, so `() -> ::Listed?` holds.
- `agrees_sound`: the checker that `certify` asks about one run holds each stored delegate the conformance read to the model, with the subclass the conformance defines.

The singular of each reader's name is read from the booted app, and the model takes it as given.

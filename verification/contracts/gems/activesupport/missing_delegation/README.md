# Missing delegation

A model that says `delegate_missing_to :reader`, where the reader is one of its `belongs_to` or `has_one` associations.

## What it writes

- For each such model: `def self.delegate_missing_to: (:reader) -> void`, with `allow_nil: true` or `allow_nil: false` when the model writes the option.
- One reader for each column reader of the association's target that the model does not answer itself, with the target's type: `def name: () -> T`. With `allow_nil: true` a type that has no nil gets one, `(T)?`.
- No reader where the model's class body holds more than defs, `attribute`, `belongs_to`, and `delegate_missing_to`, or defines `method_missing` or `respond_to_missing?`; where the target's class body changes a visibility; and for a polymorphic target. The declaration is still written, and the row of the report says why.
- A name that Active Record's base class, the application's base class, or nil answers is never forwarded, nor `marshal_dump` and `_dump`.

The model facts come from the model query stage, which runs before it: the target's column types are its `pluck_types`. The schema rows give the associations. Its report, `rows`, lists each model with its reader, target, nil policy, readers, and the reason when it has none.

## What it stands on

- The marker lines of Active Support's `delegate_missing_to` in `core_ext/module/delegation.rb` and of `generate_method_missing` in `delegation.rb`: the nil check, the forward to a public method, the nil policy, and the two names that are never forwarded.
- `missing_delegation_conformance.rb` runs in the bundle the conformances share. It checks that the generated `method_missing` is the one of the locked file, forwards through a strict and an optional forwarder (a public reader, keywords, the owner's own method first, nil with and without `allow_nil`, a private method, `marshal_dump` and `_dump`), and hands the contract the methods that the two base classes and nil answer.
- The contract writes nothing when the conformance did not run, or ran on other files.

## Why it is right

[MissingDelegation.lean](MissingDelegation.lean) models the dispatch of the generated `method_missing`. For each model with readers, `certify` checks that the declaration and each reader are the ones the rows say, with the target's type and the nil policy, and Lean proves that a public method of a present target is forwarded and that an absent target gives nil or raises by the policy.

## What it assumes

- Ordinary public association readers and delegation.
- No later method overrides or extra loading.

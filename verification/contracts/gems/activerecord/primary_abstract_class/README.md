# Primary abstract class

`ActiveRecord::Base.primary_abstract_class`, which an application's abstract root class calls.

## What it writes

`def self.primary_abstract_class: () -> self` at the header of `class ::ActiveRecord::Base`, which the model query stage declares, before the members of the models. So `ApplicationRecord.primary_abstract_class` keeps the type of the class it is called on, and an argument is refused.

## What it stands on

- The marker lines of Active Record's `primary_abstract_class` in `inheritance.rb`: the class becomes abstract, is registered as the application's record class, and another registered class is refused.
- `primary_abstract_class_conformance.rb` runs in the bundle the conformances share. It checks that the method is the one of the locked file, registers a class of its own, says it again, and lets another class be refused, and hands the five facts to the contract. It puts the application's own registration back after.
- The contract writes nothing when the conformance did not run, or ran on other files. A fact that the conformance saw otherwise is an error of the run.

## Why it is right

[PrimaryAbstractClass.lean](PrimaryAbstractClass.lean) models the registration. `certify` checks that the member is the one written, and Lean proves that the first registration keeps the receiver and that another class is refused while the first stays.

## What it assumes

- Ordinary schema decoding, association scopes and model construction.
- No custom method dispatch or later overrides.

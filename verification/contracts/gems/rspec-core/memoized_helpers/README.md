# Memoized helpers

What an example reads through RSpec's memoized helpers: `let(:parcel) { Parcel.create!(code: "P1") }`, `let!`, `subject`, and `subject(:parcel)`.

## What it gives

- `let(:name) { ... }` defines a method of the name on the example group itself. Its first call in an example runs the block as a method and stores what the block gives; that call and every later one in the example return the stored value. `let!` defines the method with `let` and calls it before each example. `subject { ... }` is `let(:subject)`, and `subject(:name) { ... }` defines the named method with `let` and makes `subject` an alias of it. `subject!` defines its methods with `subject`.
- So the method returns what its block gives. The gem types it by the value the checker gives the block written with the call, in the rounds that read the checked files (`Sigfactory.types_from_bodies = true`, with the tests checked). Where that value is untyped, so is the method, with its reason.
- A block that leaves early (`return`, `next`, `break`, `redo`, `retry`) gives another value, and one that calls `super` or yields reaches what the text does not settle: the method stays untyped. So does one that reads or writes a local of the group's body, which the block reads when an example runs, after the body may have written it again, while the checker types it where the block is written; and one that writes a local again where the checker does not follow the write. Two memoized helpers on one line stay untyped too, and so does a method that a later `let` or `def` of the same group replaces in the text.

## What the gem ships

The contract writes no signature. It ships as a contract that `forwards` `RSpec::Core::MemoizedHelpers::ClassMethods#let`: its premises are the seven methods below, and the gem follows a memoized helper to its block only where the bodies the test helper's process holds are the reviewed ones. Elsewhere each such method stays untyped, and the reason names the method that the app holds another body of.

## What it stands on

- The marker lines of `stands_on` in the locked rspec-core: the `define_method` of the block in `let`, the `let` that `let!` and `subject` call, the `subject` that `subject!` calls, the store of the block's value in each memo's `fetch_or_store`, and the memo that `__init_memoized` makes for each example.
- `memoized_helpers_conformance.rb` runs on the gem archives of the lock. It defines each kind of memoized helper on a made-up group (with the example as the block's argument, a nested group's helper of the same name, a later helper of the same name, and a memo that is not threadsafe), calls the methods on an instance of the group, and sees that each gives the very object its block gave.

## What it assumes

- No example calls a memoized helper in a `before(:context)` or `after(:context)` hook, where rspec-core raises instead.
- No file of the app defines a method of the same name on the group again, other than with a memoized helper or a def the text shows.

The type it gives is the type the checker gave the block, and the conformance sees that the method gives the block's object.

## What Lean proves

`MemoizedHelpers.lean` models the memo as a function from a key to a value or none, and a group's methods as a list of definitions.

- `the_first_call_gives_the_block` and `a_later_call_gives_the_first`: for every app, the first call in an example gives the block's value, and a later call the stored one, whatever block it is given.
- `other_keys_are_left`: a call stores nothing under another name.
- `the_last_definition_answers`: a later helper of the same name replaces the earlier.
- `agrees_sound`: the checker that `certify` asks about one run holds that each kind of helper the contract names gave the block's object.

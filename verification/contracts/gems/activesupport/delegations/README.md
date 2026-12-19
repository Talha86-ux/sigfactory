# Delegations

What an app's own `delegate` lines give: `delegate :name, to: :customer`, `delegate :total, to: :@order, allow_nil: true`.

## What it gives

- `delegate :name, to: :target` defines a public method that calls `name` once on the target, with every argument and the block, and returns what that returns.
- With `allow_nil: true`, the method returns nil when the target is nil. Without it, a nil target raises `ActiveSupport::DelegationError`. In both cases, when nil itself answers the name (`to_s`, `inspect`), the method calls it on nil.
- So the gem types such a method by the method it calls, in the rounds that read the app's own methods (`Sigfactory.types_from_bodies = true`). The target is a method or an instance variable of the same class whose type the gem decided, and that type is one class, maybe with nil. The method then returns what that class's method of the name returns, with nil only where `allow_nil: true` is given and the target can be nil. Any other target stays untyped, with the reason.

## What the gem ships

The contract writes no signature. It ships as a contract that `forwards` `Module#delegate`: its premises are `Module#delegate` and `ActiveSupport::Delegation.generate`, which writes the method, and the gem follows a delegate line only where the app holds the reviewed bodies of both. Elsewhere each delegate stays untyped, and the reason names the method that the app holds another body of.

## What it stands on

- The marker lines of `stands_on` in the locked Active Support: the `delegate` that hands its names and options to `generate`, and the `module_eval` that writes the methods.
- `delegations_conformance.rb` runs on the booted application. It writes delegates of each kind on classes of its own (to a method, to an instance variable, with a prefix, with `allow_nil`, with a name nil answers) and sees that each gives the very object its target's method gives, that it calls the target once, and what it does with a nil target.

## What Lean proves

`Delegations.lean` models the method a delegate line makes, with the target as none for nil and nil's own method of the name as none where nil does not answer it.

- `a_target_gives_its_method`: for every app, a target that is not nil gives what its method gives, with the same arguments.
- `allow_nil_gives_nil` and `no_allow_nil_raises`: a nil target that does not answer the name gives nil with allow_nil, and raises without it.
- `nil_answers_for_itself`: where nil answers the name, the delegate gives what nil's method gives.
- `no_allow_nil_never_gives_nil`: without allow_nil, and with a nil that does not answer the name, the delegate never gives nil, so its type has no nil from the delegate itself.
- `agrees_sound`: the checker that `certify` asks about one run holds that the conformance saw each kind of delegate hold.

## What it assumes

- No file of the app defines a method of the same name on the class again after the delegate line.

The type it gives is the type the gem decided for another method, and the conformance sees that the two calls give one object.

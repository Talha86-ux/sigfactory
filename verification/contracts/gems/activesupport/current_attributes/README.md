# Current attributes

What a subclass of `ActiveSupport::CurrentAttributes` answers on the class: `Current.account` for `def account` in `class Current < ActiveSupport::CurrentAttributes`.

## What it gives

- Each public instance method that the subclass defines gets a class method of the same name when Ruby adds it (`method_added`, through `ActiveSupport::Delegation.generate`). A name the class does not answer goes to `method_missing`, which sends it to the instance with `public_send`. Both call the method once on `instance`, with every argument and the block, and return what it returns.
- `instance` is the one object of the class the call is made on for the current execution context, made with `new`. So the class method returns what that class's own instance method of the name returns.
- So the gem types such a class method by the instance method it calls, in the rounds that read the app's own methods (`Sigfactory.types_from_bodies = true`). Where the instance method stays untyped, the class method stays untyped with its reason.
- An attribute's reader and writer are not part of it. `attribute` writes them, its body differs between Rails versions, and the instance reader has no def for the checker to read.

## What the gem ships

The contract writes no signature. It ships as a contract that `forwards` `ActiveSupport::CurrentAttributes::<<self#method_added`: its premises are `method_added`, `instance`, `method_missing`, and `ActiveSupport::Delegation.generate`. The gem follows a class method only where the app holds the reviewed bodies of all four. Elsewhere each class method stays untyped, and the reason names the method that the app holds another body of.

## What it stands on

- The marker lines of `stands_on` in the locked Active Support.
- `current_attributes_conformance.rb` runs on the booted application. It writes a subclass of its own with a def, a def with arguments and a block, and a method of an included module, and a subclass of that one. It sees that each class method gives the very object its instance method gives, that it calls the instance method once, and that each class has one instance of its own class.

## What Lean proves

`CurrentAttributes.lean` models the kept instances as a function from a class's key to an instance or none, and the class method as the instance method on the instance `instance` gives.

- `class_call_is_the_instance_call`: for every app, a class method gives what the instance method gives on the kept instance, with the same arguments.
- `one_instance_for_a_class`: a second call on the same class reaches the instance the first one made.
- `a_subclass_has_its_own`: a call on one class leaves the instance of every other class as it was.
- `agrees_sound`: the checker that `certify` asks about one run holds that the conformance saw each kind of class method give what the instance method gave.

## What it assumes

- No file of the app defines a class method of the same name on the subclass, which Rails would keep.

The type it gives is the type the gem decided for another method, and the conformance sees that the two calls give one object.

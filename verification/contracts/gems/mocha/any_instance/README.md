# Any instance

What `any_instance` gives on a class that Mocha's class methods extend: `Parcel.any_instance.stubs(:weight)`.

## What the gem ships

- `Mocha::ClassMethods#any_instance` gets `() -> ::Mocha::ClassMethods::AnyInstance` (`gives`), keeping `@any_instance`.
- It stands on one body of the locked Mocha: `Mocha::ClassMethods#any_instance` is `@any_instance ||= AnyInstance.new(self)`.

## What it stands on

- The marker line of `stands_on` in the locked Mocha.
- `any_instance_conformance.rb` runs on the archives: the locked Mocha is installed for a child Ruby. It extends two classes of its own with Mocha's class methods, and sees that the proxy is the library's class and belongs to the class, that a second call gives the same proxy, and that the other class gets another one.

## What Lean proves

`AnyInstance.lean` models the body with the variable as none until it is written.

- `never_nil`: for every app, the variable holds a proxy after any call, so no call gives nil.
- `a_second_call_gives_the_first`: a second call gives the proxy the first one gave.
- `agrees_sound`: the checker that `certify` asks about one run holds the class of the proxy, and that a second call gave the same one and another class another one.

## What it assumes

- Only the class method writes `@any_instance`, and the checked files leave the variable alone.
- The library still builds its own instance proxy, and no other gem overwrites the variable.

# Helper methods

What a view reads through a controller's helper method: `current_cart`, `store_name`, and every other name that `helper_method` lists.

## What it gives

- `helper_method :name` writes a def of the name into the controller's `HelperMethods` module, which the controller's views mix in. The def passes every argument and the block to the controller's method of the name, with `send`, and returns what that returns.
- So the def returns what the controller's method returns. The gem types it by that method, with the methods that override it, in the rounds that read the app's own methods (`Sigfactory.types_from_bodies = true`). Where that method stays untyped, so does the def, with its reason.

## What the gem ships

The contract writes no signature. It ships as a contract that `forwards` `AbstractController::Helpers::ClassMethods#helper_method`: its premises are the three methods below, and the gem follows a helper method to the controller's method only where the app holds the reviewed bodies of all three. Elsewhere each helper method stays untyped, and the reason names the method that the app holds another body of.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack: the `class_eval` that writes the def in `helper_method`, the module that `_helpers_for_modification` gives, and the `HelperMethods` constant that `define_helpers_module` sets.
- `helper_methods_conformance.rb` runs on the booted application. It makes a controller with helper methods of each kind (no argument, arguments and keywords, a block, a private method, and one that a subclass overrides), and calls each through the view of the subclass. It sees that the view gets the very object the controller's method gives, and that a named controller's module is its `HelperMethods` constant.

## What it assumes

- A controller's `HelperMethods` module is mixed only into the views of that controller and its subclasses, so the view's controller is one of them.
- No file of the app defines a method of the same name on the `HelperMethods` module again.

## What Lean proves

`HelperMethods.lean` models the def that `helper_method` writes, which calls `controller.send(name, ...)`, and the lookup `send` does from the controller's class through its ancestors, private methods included.

- `helper_gives_what_the_controller_gives`: a view's call of the helper gives exactly what the controller's own method of the name gives for the same arguments and block, wherever in the chain it is defined. That is the forwarding the contract records, so the gem types the helper by the controller's method.
- `an_override_answers_first`: a subclass's def of the name answers ahead of the one it overrides.
- `a_def_written_again_breaks_it` and `another_controller_breaks_it`: a def written again in the module, and the module mixed into the view of another controller, give another value, which the two assumptions rule out.
- `agrees_sound`: the checker that `certify` asks about one run holds each kind of call the conformance made to the same object.

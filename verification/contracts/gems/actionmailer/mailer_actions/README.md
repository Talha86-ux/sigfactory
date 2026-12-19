# Mailer actions

Rails lists public actions. Its missing class method builds a delivery
that keeps the action and arguments until it runs the instance method.
The conformance checks a public and a private method on its own mailer.

The gem marks a class call only when the checked bodies still hold and
the mailer declares the instance action. Rails supplies the view prefixes
in lookup order. A rename tool needs them because a template can use the
action name without spelling it in Ruby. The mark alone does not prove
that a template or a translation key is safe to move.

## What Lean proves

`MailerActions.lean` models the class's `method_missing` and `respond_to_missing?` over `action_methods`, and what a `MessageDelivery` runs.

- `delivery_runs_the_action`: a class call that gives a delivery named a public action that is not internal, and the delivery runs that instance action with the arguments the class call got. That is the forwarding the contract records.
- `responds_exactly_when_it_delivers`: `respond_to?` on the class answers true exactly for the names a class call turns into a delivery.
- `a_private_method_is_no_class_call`: a method that `public_instance_methods` leaves out gives no delivery.
- `agrees_sound`: the checker that `certify` asks about one run holds the class the conformance saw to `MessageDelivery`.

# Mailer actions

Rails lists public actions. Its missing class method builds a delivery
that keeps the action and arguments until it runs the instance method.
The conformance checks a public and a private method on its own mailer.

The gem marks a class call only when the checked bodies still hold and
the mailer declares the instance action. Rails supplies the view prefixes
in lookup order. A rename tool needs them because a template can use the
action name without spelling it in Ruby. The mark alone does not prove
that a template or a translation key is safe to move.

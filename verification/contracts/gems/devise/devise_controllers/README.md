# Devise controllers

Devise's two controllers that an application inherits most, with the superclass the application sets, and `sign_in_and_redirect` on every controller.

## What it writes

- `class ::DeviseController < ::<parent>`, where the parent is the controller that `Devise.parent_controller` names in the booted application (`ApplicationController` unless the application sets another).
- `class ::Devise::OmniauthCallbacksController < ::DeviseController`.
- `Devise::Controllers::Helpers#sign_in_and_redirect` as `(untyped, *untyped, **untyped) -> untyped`, and `ActionController::Base` including that module. A trailing hash or keywords reach the method's rest parameter, and its value is the value of `redirect_to`.

The classes have no members of their own here. A class of the application that inherits one of them is a controller, so the skeletons declare it with its superclass and its own methods, and it reads `params`, the route helpers, and the rest of `ActionController::Base` through the chain.

The contract writes nothing when the parent is no controller that the signatures before it declare: no class that reaches `ActionController::Base` or `ActionController::API` through the superclasses they declare. It writes nothing either when they declare one of the two classes already.

## What it stands on

- The class lines of `app/controllers/devise_controller.rb` and `app/controllers/devise/omniauth_callbacks_controller.rb` in the locked Devise, read with Prism: `DeviseController` names `Devise.parent_controller.constantize`, and the callbacks controller names `DeviseController`.
- The engine in `lib/devise/rails.rb`, read with Prism: an initializer whose block is the one call `Devise.include_helpers(Devise::Controllers)`.
- The marker lines of `stands_on` in `lib/devise.rb` and `lib/devise/controllers/helpers.rb`: `Devise.include_helpers` includes the scope's `Helpers` on the load hook of each controller, and the body of `sign_in_and_redirect`. Both bodies are on the reviewed list.
- `devise_controllers_conformance.rb` runs in the booted application (`on: :application`). It reads `Devise.parent_controller`, loads both controllers as the application loads them, and sees the superclass of each, that `ActionController::Base` includes `Devise::Controllers::Helpers`, and where `sign_in_and_redirect` is defined, with its parameters. It answers nothing when the application defines no class that the parent names.
- The contract stops the run when the conformance saw another superclass, or another `sign_in_and_redirect`.

## Why it is right

`DeviseControllers.lean` gives each class the superclass that its locked class line names (`superOf`): the parent for `DeviseController`, whatever the application calls it, and `DeviseController` for the callbacks controller, so the callbacks controller reaches the parent (`callbacks_reach_parent`). A checker, `accepts`, takes the written superclasses of both classes, and `accepted_is_the_source` says that an accepted one is the one the source names.

`certify` in `devise_controllers.rb` reads each written superclass from the RBS, decodes it to a class of the model by the parent the conformance saw, and hands both to `accepts`.
`devise_controllers_certificate_test.rb` shows that Lean refuses another parent, a callbacks controller that skips `DeviseController`, and a class the RBS lost.
`examples` checks a class that inherits the callbacks controller: it reads `params`, and calls `sign_in_and_redirect` with keywords and with a scope and a record, and not with nothing.

## What it assumes

- No file of the application defines `DeviseController` or `Devise::OmniauthCallbacksController` again.
- `Devise.parent_controller` does not change after the application boots. `DeviseController` reads it once, when its file loads.

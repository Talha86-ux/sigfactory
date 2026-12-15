# Devise and Warden helpers

The helpers that a literal `devise_for` defines on controllers, and the test helpers `sign_in` and `login_as` on the test classes that include their modules.

## What it writes

- For each literal `devise_for` at the top of the draw block in `config/routes.rb`, `current_<scope>`, `<scope>_signed_in?`, `authenticate_<scope>!`, and `<scope>_session` on `ActionController::Base`. The names come from `Devise::Mapping` for that call. A `devise_for` inside `namespace`, or inside a condition, is not read: the file alone does not settle the model.
- `<scope>_signed_in?` is bool, and `current_<scope>` is the mapping's class or nil, as `::User?`: the conformance sees it return one of the two. It is `::User?` also in an action behind `authenticate_<scope>!`, because that filter is not a type. `authenticate_<scope>!` stays untyped, because a failed authentication throws, and so does `<scope>_session`.
- The gem ships the types of `current_<scope>` and `<scope>_signed_in?` (`gives`, with `define_helpers` as the generator), for each mapping the booted application holds, while `define_helpers` made the method there with a body that someone read, and no file of the application writes `@current_<scope>`.
- The gem also ships a guard of `authenticate_<scope>!` (`guards`): in a def of the application's controllers that every way in reaches only after that before callback, the gem reads `current_<scope>` as the mapping's class with no nil. The callback calls `warden.authenticate!` for the scope, which throws unless Warden finds a user, and Warden then holds that user, which `current_<scope>` reads through `warden.authenticate`. It stands only where nothing of the application answers `devise_controller?` or `warden` ahead of Devise's module, no def on the way signs out or writes `@current_<scope>`, and the controller descends from `ActionController::Base` or `ActionController::API` through the application's own classes, so it is no `DeviseController`. An `authenticate_<scope>!` of the application's own guards only as one statement that redirects, heads, renders, or raises unless the scope is signed in; Rails then stops the callbacks through the terminator of its process_action chain, which reads `performed?`.
- `sign_in` where a test class includes `Devise::Test::ControllerHelpers` in its class body, and `login_as` where one includes `Warden::Test::Helpers` the same way. The record is required and `scope:` is an optional keyword. An include written inside a method adds nothing, and so does one in a class that the signatures before this contract do not declare: the include would close that class and lose the methods its own file defines.

## What it stands on

- The marker lines of `stands_on` in the locked Devise and Warden: how `add_mapping` defines the helpers, the bodies of the helpers, the bodies of `sign_in`, `login_as`, and Warden's `authenticate`, and for the guard, Warden's `authenticate!`, `_perform_authentication`, and `user`, Devise's `devise_controller?` and `warden`, Rails' `performed?`, `render`, `redirect_to`, and `head`, and the line of the terminator of a controller's callbacks. A lock without Devise leaves the contract out; a bundle that holds no Devise or no Warden, or other files than the locked ones, leaves it unresolved.
- `asks("config/routes.rb")`: the contract reads the literal `devise_for` calls from the application's routes, and the conformance builds those mappings and no others.
- `devise_conformance.rb` runs in the target's bundle (`on: :target`), where the shop holds no Devise. It boots no application: it builds each `Devise::Mapping`, calls the helpers with a stand-in warden that returns one record and then nil, signs a record in and out on a real Warden proxy, and calls `sign_in` and `login_as` with no record.
- The contract stops the run when the conformance saw another return, or a call with no record that did not raise `ArgumentError`.

## Why it is right

`Devise.lean` gives each helper the kind that its locked body returns (`runtime`) and the kind that the signature writes (`emitted`), and the same kinds by what each helper is (`Helper`, `kind`), so that Lean decides a written return on a constructor and not on a name (`user_helpers_are_emitted` ties the two for one scope). A checker, `writes`, accepts a written return only when it is the helper's kind.

`certify` in `devise.rb` decodes the return of each helper of this run's mappings, and of `sign_in` and `login_as`, from the written RBS and hands it to `writes` with the helper it built the name from.
`devise_certificate_test.rb` shows that Lean refuses a return the RBS changed, and that a helper the RBS lost stops the certificate.
`examples` calls the helpers on a controller, and `sign_in` and `login_as` on classes that include their modules. It refuses `current_<scope>` with an argument, `sign_in` and `login_as` with no record, and `sign_in` with two records.

## What it assumes

- `devise_for` is a literal symbol at the top of the draw block.
- `current_<scope>` returns the mapping's class or nil.
- A test helper include is written in the class body.

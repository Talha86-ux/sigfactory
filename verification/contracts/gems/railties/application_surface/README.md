# The application surface

`Rails.application`, the string configuration options that the application reads, its route set and URL helpers, the classes that include those helpers, and the class methods that only forward to one of them.

## What it writes

Only for an application that boots the conventional way: `config/environment.rb` requires `application` and calls `Rails.application.initialize!`, and one class that inherits `Rails::Application` overrides none of `instance`, `initialize`, `initialize!`, `routes`, and `config`. No checked file may assign `Rails.application` or `Rails.app_class`, and every configuration file must be inside the application's root.

- `Rails.application` returns `::Rails::Application`. Methods that the application defines on the object itself, in `class << Rails.application`, are untyped members of an interface, `Rails::_ApplicationObject`, and `Rails.application` then returns the application intersected with it.
- `Rails.application.config` is `Rails::_ApplicationConfig` when the application has a custom option: one that the code reads, that the configuration class does not define, and that is assigned once, to a literal String, in the body of the application class. The option reads as `::String`.
- `Rails.application.routes` is `Rails::_ApplicationRoutes` when the routes stage observed path helpers, and its `url_helpers` is a module with each of those helpers, with the overloads that the routes stage writes. The URL forms and the helpers that the conformance could not observe are untyped.
- A top-level class whose body includes `Rails.application.routes.url_helpers` directly gets the helpers it does not define itself. A constructor with one required argument that it only assigns to an instance variable gets that shape, `(top) -> void`. `included_routes.rb` reads those classes.
- A class method of an already declared class whose body only returns a known option, or passes its one argument unchanged to a helper with one required part, gets the type of what it forwards to.
- Every other public method of Rails, the application, the route set, and the helper module is declared untyped, so the closed types refuse none of them.

## What it stands on

- The marker lines of `stands_on` in the locked Railties and Action Pack: how `Rails.application` finds the registered class, how an application class registers itself, how the engine keeps its route set and the configuration its options, and how the route set builds its helper module.
- `application_surface_conformance.rb` runs in the shop's booted application, on the gems that the conformances share. It checks that Rails has no application before a class registers one, that the booted application is the one instance of the registered class, that the route set gives a module of helpers, and that an option set at run time reads back. It hands the contract the names that the configuration class reserves and the public methods of the four objects.
- The routes stage before it gives the path helpers.

## Why it is right

`ApplicationSurface.lean` says that `Rails.application` is the cached instance or the registered one, that a class's own helper wins over an included one, that a constructor that assigns its argument stores it, and that a forwarder gives what its target gives. Its checker, `accepts`, takes the two sides of one run: what the report says each method must be, and what the written RBS declares, and the theorems `accepted_*` say what an accepted pair holds.

`certify` in `application_surface.rb` builds the expected side from the report (the routes' overloads, the options' types, the included helpers, and the forwarders) and reads the written side from the RBS, and Lean decides `accepts` on the two.
`application_surface_certificate_test.rb` shows that Lean refuses a type taken out of both the report and the RBS, a type changed in the RBS alone, and another return of `Rails.application`.
`examples` calls a helper that needs an argument with and without it through `Rails.application`, each forwarder as a String and as an Integer, and an included helper on a class that inherits the including class, with its constructor where it has one.

## What it assumes

- Configuration and application boot run before the application's code.
- Rails keeps the configured application and its routes.
- A literal configuration assignment is not replaced later.

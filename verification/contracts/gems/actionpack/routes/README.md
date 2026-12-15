# Routes

Named route helpers: `parcel_path(parcel)`, `search_path(q: "ink", format: :json)`.

## What it writes

- Each `_path` helper of the application's routes, on each controller that strong_parameters stands on, with its required path keys (positional or as keywords), its format (positional only where the path has a format segment), `anchor:`, and the query keys that the application passes as string literals.
- The same helpers on `ActionController::TestCase` where the test helper requires `rails/test_help`, on `ActionDispatch::SystemTestCase` where a test inherits from it, and on `ActionView::Base` where the application has helpers, when the locked sources hold the lines that give the routes there.
- Each `_url` form, and each helper that it could not type, untyped on the same classes, so a misspelled helper is still refused.
- `ActionDispatch::Routing::_PathParameter`, and `to_param: () -> ::String?` on a model whose `to_param` reads a nullable string column, or that keeps Active Record's own `to_param`.

## What it asks the application

- `config/routes.rb`: the routes that a literal subset of the routing DSL draws (`route_plan.rb`): a root route, named static GET routes, and resources with simple singularization, explicit actions, member POST routes, and nested singleton resources. Where the file goes outside that subset, as Writebook and CodeTriage do, the body of the draw block, the files it requires first, and the application class the draw names.
- The controllers and the tests (`{app/controllers,test}/**/*.rb`): the literal keywords that a call of a path helper passes, the candidates for query keys (`route_queries.rb`).

A routes file that the application does not have, or one with no draw that these read, stops the contract.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack: `resources` and `member` of the mapper, and the name, the size of the required parts, and the `to_param` of an argument in the route set.
- The lines of the parts that only some applications reach (`stands_on ..., part:`): Active Record's own `to_param` (`default_parameter`), the routes of a controller test (`test_case_routes`), of a system test (`system_test_routes`), and of a view (`view_routes`). Where the lock does not hold a part's lines, the contract leaves that part out.
- `routes_conformance.rb` runs in the application of the run (`on: :application`): the copy of the target where the run names a bundle of the target's own, and the shop otherwise. It draws the rows, or the application's own block, in a fresh route set, and observes each named path helper: its required keys, its format segment, positional and named path arguments, `format`, `anchor`, missing arguments, a parameter with a nil `to_param`, the query keys it round-trips, and that a module that includes the helpers answers the same. A helper whose route has a path segment constraint, or that `direct` defines, stays untyped. Then it calls a named route in a view, in a controller test, and in a system test, and Active Record's own `to_param`. It reads and writes no database.
- A draw block that names the application's own constants, such as a model's format in a constraint, needs that application booted. Drawn in the shop it raises `NameError`, and the contract writes nothing with the name it missed.

## Why it is right

`Routes.lean` models the route names, the required path keys, and the call shapes that a helper takes. `certify` in `routes.rb` gives two kinds of statement for one run:

- Where the plan read rows, the helpers the conformance saw are the ones the model derives from the rows (`sameCases`, by the kernel).
- For each helper written on a controller root, the shapes of its overloads, read from the written signatures, are the ones the model gives its route.

`route_shapes.rb` writes the signature of one path helper (`RouteShapes.overloads`), and makes the Lean text of both sides of a helper from the same types. The integration contract and the application surface contract use it too, for the helpers they write on an integration test and on other classes.

For a root route, Rails ignores an extra positional format argument and treats keyword `format` as a query parameter; the contract accepts the keyword form. A required path key or a reserved Rails option never becomes a query key. Mixed positional and named path parameters, non-string query values, and application changes to the routes stay outside the model.

`examples` calls each helper on the first controller root in each form the signatures take, and checks that a format where the path has none, a missing path key, and a query value that is no String are refused.

## What it assumes

- The standard Rails inflector and draw context, standard path helper options on a normal return, and no replacement of a helper.
- A controller receives the application's routes, a controller test names the controller it tests, and a system test's routes are the application's.
- No gem replaces Active Record's `to_param`, where the default one is typed.

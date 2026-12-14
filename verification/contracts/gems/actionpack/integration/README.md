# Integration tests

The requests and assertions of `ActionDispatch::IntegrationTest`: `get`, `post`, `assert_response`, `assert_select`, and the path helpers of the application's routes.

## What it writes

- For an application with a direct subclass of `ActionDispatch::IntegrationTest`, `get` and `post` take a path and the keywords the locked `Session#process` takes, and return the status as `Integer`. A keyword with no type in the contract (`KEYWORD_TYPES`) stays untyped, so `query:` and `body:` of Rails 8.2 come with their types and another keyword comes untyped.
- `assert_response` takes an `Integer` or a `Symbol` and returns `true`.
- `assert_select` takes a CSS selector and a comparison, positional or as keywords (`text:`, `count:`, and the rest), and returns the matched `Nokogiri::XML::NodeSet`, or nil: asking for no `body` with a count of zero returns nil.
- `Nokogiri` and its node set are declared with every public method the locked Nokogiri answers, untyped, so the declaration refuses none.
- The named path helpers of the routes, with the overloads the routes contract writes, and the route helpers it left untyped, untyped.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack, Rails DOM Testing, Rack Test, and Rack: `get` and `post` forward to `process`, which returns the status of the last response; the test includes the assertions and the routes' url helpers; `assert_select` returns nil for a selection of no body and the matched nodes otherwise.
- The keywords of `Session#process`, read from the locked method (`derives`). A `process` of another shape stops the contract.
- `integration_conformance.rb` runs in the target's bundle with no application: it sends requests and runs assertions against a Rack lambda with a route set of its own, and lists the public methods of Nokogiri and of its node set. The contract holds what it saw to the results it types.

## Why it is right

`Integration.lean` says what each operation returns: a request an integer, a response assertion true, and a selection nil for no body with a count of zero and nodes otherwise.
`covers` accepts the return kinds of a written overload only when they are what the model admits, and `modeled_results_admitted` proves that every result the model gives is among kinds that `covers` accepts.

`certify` in `integration.rb` decodes the return of each overload of `get`, `post`, `assert_response`, and `assert_select` from the written RBS and hands it to Lean.
It also holds each route helper written on `ActionDispatch::IntegrationTest` to the routes model, as the routes contract does for a controller: the certificate imports `Routes` (`certifies_with "routes"`), and `route_shapes.rb` beside the routes contract turns a helper and its overloads into the two sides of `sameCases`.
`integration_certificate_test.rb` shows that Lean refuses a request that returns another type, a selection that never returns nil, a response assertion that may return nil, and a route helper with an overload taken away or a required key more.

## What it assumes

- The test runs the standard Rails integration session and response assertions.
- The Rack application exposes the application's RouteSet.
- The calls return normally for standard request values and ordinary CSS selectors.

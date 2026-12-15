# Request and response

What a controller reads from the request and the response of the request it runs in: `request.env["HTTP_HOST"]`, `request.xhr?`, `request.fullpath`, `request.headers["X-Parcel"] = "stamped"`, `response.headers["Cache-Control"] = "no-store"`.

## What it writes

- A controller of `ActionController::Base` gets `request`, which gives `ActionDispatch::Request`, and `response`, which gives `ActionDispatch::Response`. A reader that an earlier contract wrote, such as the `request` of the cookies contract, is not written again.
- `Request#env` gives `Hash[String, untyped]`. It is Rack's env hash, keyed by Strings.
- `xml_http_request?` and its alias `xhr?` give `bool`. `path` and `fullpath` give `String`. `user_agent` gives `untyped`, the value of the header in the env.
- `Request#headers` gives `ActionDispatch::Http::Headers`. Its `[]` and `[]=` take a `String` or a `Symbol`, which `env_name` converts with `to_s`.
- `Response#headers` gives `Rack::Headers`, a `Hash[String, untyped]`. A name must be a `String`, because `[]=` calls `downcase` on it.
- A value read from the env or from a header is `untyped`.

`format` stays out. `format.json?` goes through `Mime::Type#method_missing`, and no plain type gives those readers. `session_options` stays out too, because its class depends on the session store.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack and Rack: the bodies of `get_header`, `path`, `fullpath`, `user_agent`, `xml_http_request?`, `Request#headers`, the reader and the writer of `Http::Headers`, `Response#initialize`, and `Rack::Headers#[]=`.
- The parameter contract (`strong_parameters`) found the controllers and their ancestry. With no such ancestry the contract writes nothing.
- `request_and_response_conformance.rb` runs on the booted application. It gives a controller a request and a response as dispatch does. It reads the class of each reader, `xhr?` with and without the header, `path` and `fullpath` with a query string, `user_agent` with and without the header, and a request header and a response header after a write. It sees that `xhr?` is `xml_http_request?`, that the env keys are Strings, and that a controller with no request has none. The contract writes only when the gems give the answers in `SEEN`.

## What it assumes

- Standard Rails request dispatch: the controller runs inside a request. `request` and `response` are nil before dispatch sets them.
- The response's headers are Rack's `Headers`, as on Rack 3.

The contract has no Lean model: every type it writes is a class name that the conformance sees, a String or a bool that a body gives, or `untyped`.

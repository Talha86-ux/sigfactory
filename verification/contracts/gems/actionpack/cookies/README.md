# Cookies

What a controller reads from request cookies: `request.cookies["flag"]`, `cookies[:count]`, `cookies.permanent.signed`.

## What it writes

- `ActionDispatch::Request#cookies` gives `Hash[String, String?]`: Rack's header parser gives nil for an entry with no equals sign.
- `Request#cookie_jar` and a controller's private `cookies` give `ActionDispatch::Cookies::CookieJar`.
- `permanent`, `signed`, and `encrypted` give the jar class of each.
- `each` on a controller's jar yields each name as a `String` with its value as `top`, and gives the jar's hash. `delete` gives the value it removed, or nil for a name the jar lacks, as `top`.
- A read with `[]` from any jar gives `top`, and a write takes `top`. A jar can hold any Ruby object within one request, and a signed or encrypted jar decodes what the serializer gives. A caller refines the value before it uses it as a string.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack and Rack.
- The parameter contract (`strong_parameters`) found the controllers and their ancestry. With no such ancestry the contract writes nothing.
- `cookies_conformance.rb` runs on the booted application. It reads a header with an entry that has no value, writes an integer to the raw jar and reads it before and after the wire, decodes a signed false, a signed integer, an encrypted array, and invalid values, and walks and deletes the names of a jar. It hands the contract the kinds of those values and the classes of the jars.

## Why it is right

`Cookies.lean` models the values a header read and a jar read can give. Its checker `accepts` takes what the conformance saw and the return types as the written RBS declares them: the header gives only strings or nil, a raw jar read can give another value, the jar classes are there and the permanent signed jar is the signed one, and each written return type names those classes.

`certify` in `cookies.rb` decodes the return types from the written RBS and hands them to the checker with what the conformance saw.
`cookies_certificate_test.rb` shows that Lean refuses a type taken out of both the report and the RBS, and a type changed in the RBS alone.

## What it assumes

- Standard Rails request and cookie dispatch.
- Rack's cookie cache comes from an HTTP header, and no middleware or file of the application replaces it.

# Cookie writers

`SecureRandom.hex`, and the signed cookies that a controller fills with it:

```ruby
def ticket
  value = cookies.signed[:ticket]
  if value.blank?
    value = SecureRandom.hex(16)
    cookies.permanent.signed[:ticket] = value
  end
  value
end
```

## What it writes

- `SecureRandom.hex` with an optional integer gives a `String`.

The audit of the application's files goes into the report, and not into the RBS. It finds each controller method that reads a literal signed-cookie key and fills it with `SecureRandom.hex` on a blank value, with the places of the read and the write, and counts the direct writes of that key. Such a method gives a `String` only when it is the one writer of the key: a dynamic key, a jar that leaves the recognized access, or another writer each take that result away.

## What it stands on

- The marker lines of `stands_on` in the locked securerandom, and the two lines of `hex` in the running Ruby's `random/formatter.rb`. That file is in no gem archive, so the block of `stands_on` adds its evidence to the evidence of securerandom's file.
- The controllers that the parameter contract (`strong_parameters`) found. With none, the audit has no candidate, and the contract still writes the type of `hex`. It does not depend on the cookie contract.
- `cookie_writers_conformance.rb` runs on the booted application. It checks that `hex` is the formatter of the plan, measures the length of `hex` for some counts of bytes, runs the issuer above through two requests, and shows that a legacy signed integer survives it. With another formatter it hands over no `hex`, and the contract writes nothing.

## Why it is right

`CookieWriters.lean` proves that the hex model gives two digits a byte (`hex_length`), each under 16, and that the issuer gives a string when the cached value is absent or a string. `legacy_value_refutes_unconditional_string` shows why the cookie's result stays conditional.
It has two checkers: `checkLengths` accepts the measured lengths only when each is what the model gives for its count of bytes, and `accepts` takes the class of a fresh value and the return type that the RBS writes, and accepts only the string on both sides.

`certify` in `cookie_writers.rb` hands the checkers what the conformance saw and the return type from the written RBS.
`cookie_writers_certificate_test.rb` shows that Lean refuses a type taken out of both the report and the RBS, a type changed in the RBS alone, and a length that differs.

## What it assumes

- Standard cookie signing and `blank?` dispatch.
- For the audit: only the audited issuer has written the key under the active signer, no authenticated cookie holds a value that is not a string, and nothing writes the key through reflection, other code, or a middleware.

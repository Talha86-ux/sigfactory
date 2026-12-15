# Redirects

`redirect_to` in a controller: a string or a named route, a status, and the flash keys Rails adds, returning the status.

## What it writes

- For an application whose controllers the parameter contract read, `redirect_to` takes a string, the options as keywords or as one hash, and returns `Integer`.
- It also takes URL options: a hash with symbol or string keys before the options (`redirect_url`), or keywords with nothing before them. Ruby hands keywords alone over as that hash, so `url_for` reads them: a `status:` among them is the status, and a flash type among them is a part of the URL.
- The options are `status:` (an `Integer` or a `Symbol`), `allow_other_host:`, the two flash types Rails adds (`notice:` and `alert:`), and `flash:` with a hash. Rails moves the flash keys to the flash before the response reads the rest, and drops any other key without a word, so the contract refuses it.
- A symbol target is a named route that the route conformance typed with no required parts: `url_for` sends that symbol to the route's url helper with no arguments. A route that needs a part, or one the route contract left untyped, is not a destination. With such routes the contract also writes `redirect_route`, the union of their symbols, and the two overloads that take it.
- An application with a file that calls `add_flash_types` gets no contract, because its controllers take more keys than the two Rails adds.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack: `redirect_to` assigns the status it reads from the options, raises on a second redirect, and calls `url_for`; `url_for` sends a symbol to the url helper of that name; the flash takes its types and `:flash` before the response; the instrumented `redirect_to` returns what the method returned.
- The flash types are read from the one `add_flash_types` call of the locked `flash.rb`.
- Active Support's notifications yield the payload and return the block's result, and Rack's `status_code` looks a symbol up in its table.
- `redirects_conformance.rb` runs `redirect_to` in controllers of the booted application with five statuses, once more under a notification subscriber, with an unknown status symbol, with the flash keys, with a symbol of a route, one that needs a part, and one with no helper, and with URL options as keywords alone, as a hash with string keys before the flash, and as a hash whose own status wins, on a route set of its own.

## Why it is right

`Redirects.lean` says which keys go to the flash and which to the response, which keywords a redirect takes for given flash types, and which symbols are destinations for the observed helpers.
`checkRedirect` accepts an observed status and result only when a redirect assigning that status returns it, and `accepted_redirect_returns_its_status` proves that for every status.

`certify` in `redirects.rb` hands Lean the flash types of the locked source, the keywords of each written overload and of `redirect_options`, the symbols of `redirect_route` against the helpers the route conformance observed, and each status the conformance saw.
`redirects_certificate_test.rb` shows that Lean refuses a symbol or a keyword that was taken out or changed, a symbol of a route that needs a part or of an untyped route, a keyword that is not optional, and a redirect that returned another status.

## What it assumes

- Controllers keep the ordinary response state, and Rails dispatches the redirect.
- The flash types are only the two that Rails adds.
- With a symbol destination: a symbol destination is a named route with no required parts.

# Controller responses

What a controller gives from `head`, and from a private wrapper that ends in `head` or in a `respond_to` block: `head :no_content`, `def finish = respond_to { |format| format.html { redirect_to "/parcels" } }`.

## What it writes

- `ActionController::Base#head` gives `true`, with or without options, and `respond_to` takes a block of the collector. An option other than `location:` and `content_type:` becomes a header.
- The collector has a method for each format that the conformance saw registered: `html`, and `turbo_stream` where turbo-rails registers it. Each takes a block or none.
- A wrapper of a controller whose one statement is `head` with a literal status gives `true`.
- A wrapper whose one statement is a `respond_to` gives the union of what its arms give: `true` for `head`, and `::Integer` for a `redirect_to` of a string or of a path helper that the route contract typed, with plain arguments. A redirect counts only where the redirect contract wrote.
- Each wrapper keeps its visibility, and the `respond_to` of a wrapper gets a note for the checker at the end of its line in a copy of the checked file (`end #: (::Integer | true)`). The application's own file stays as it is.
- Variant blocks, implicit responses, formats with no block or another format, arms with other bodies, and a controller that defines `head`, `redirect_to`, or `respond_to` stay unresolved.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack. A text that is a list is the one line as one Rails version or another writes it.
- The part `turbo`: the line of turbo-rails that registers the Turbo Stream type. Without it the wrappers have the HTML arm alone.
- The parameter contract (`strong_parameters`) found the controllers. With none the contract writes nothing.
- `controller_responses_conformance.rb` runs on the booted shop on the files of the plan. It sees `head :no_content` give true with an empty 204 response, a second `head` raise, `head` with an option set that header, each registered format run its own arm (a redirect gives 302, `head` gives true), a format with no block give nil, an unregistered format raise, and the first block of a format win. It hands the contract what it saw, and the contract stops the run where head, the format with no block, the unregistered format, or the second block gave another value.

## Why it is right

`ControllerResponses.lean` proves that the kind a format selects comes from a registered arm, and that a union that `covers` the arms admits the kind any format selects.

`certify` in `controller_responses.rb` states, for each format that the conformance ran, that its arm gave the kind the model chooses; that each overload of the written `head` gives what the conformance saw `head` give; and, for each wrapper, that the written visibility is the one read from the controller and that the written union covers the arms read from it.
`controller_responses_certificate_test.rb` shows that Lean refuses an arm taken out of the written union, a format that gave another kind, a `head` that the RBS alone calls an Integer, and a wrapper made public in the RBS alone.

## What it assumes

- Standard Rails controller and MIME dispatch.
- The MIME registrations of the locked archives are active.
- No dynamic overrides of `head`, `redirect_to`, or `respond_to`.
- Only normal return values.

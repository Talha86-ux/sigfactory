# Effects

A model method that ends in `true` after `false` exits returns `bool`, and one that ends in a Turbo broadcast of `self` returns the subscribers or nil, where the application's test adapter is Action Cable's.

## What it writes

- In a model's class, for each public method with required parameters only, no `rescue`, `ensure`, nested `def`, or lambda, and a single definition:
  - `bool`, where every `return` is `return false` and the last statement is `true`;
  - `::Array[top]?`, where the part `cable` stands, every `return` is a bare `return`, and the last statement is `broadcast_replace_to self` or `broadcast_append_to self` (in a model that does not define those itself), or a call of another such method of the model with the same number of plain arguments. A private method of that kind is followed through and not written.
- The argument types come from the calls of the application's tests on an instance variable that the flow contract typed: a literal String, Integer, or boolean, a fixture label, a variable that a fixture label set, or another typed instance variable. A method is written only when every call gives the same types. These are hypotheses from the tests, not the domain of the method.
- The report keeps every row (written or not), with its calls, for the effect probe at the end of the pipeline.

## What it stands on

- The `bool` methods stand on Ruby alone.
- The part `cable`: the marker lines of `stands_on ..., part: :cable, partial: true` in the locked turbo-rails (`broadcast_replace_to` and `broadcast_append_to` send `Turbo::StreamsChannel`'s broadcast unless broadcasts are suppressed, and the stream broadcast reaches `ActionCable.server.broadcast`) and Action Cable (the server's broadcast goes to the pubsub adapter, and the test adapter is an async, inline adapter whose subscriber map returns early with no subscriber). Each text is the start of its line.
- The application's `config/cable.yml` (`asks`): a file under the root, with no ERB, whose `test` entry names the adapter `test`. Any other file, or one that does not parse, leaves the part out.
- `effects_conformance.rb` runs each case of the model on a real Action Cable server with the inline, async, and test adapters: a command that may stop early, a broadcast that may be suppressed, and a channel that may have a subscriber. Where the command returns the subscribers, they are the channel's, and the subscriber gets the message.

## Why it is right

`Effects.lean` models a chain of guards that ends in a subscriber lookup.
`array_iff` proves that the result is the subscribers exactly when a subscriber listens and no guard stopped the chain, and `no_subscribers` that a channel with no subscriber gives nil.
`Array[top]` leaves the element type open.

There is no certificate: the model has no checker that takes one written row, so Lean has nothing to decide on a run.

## What it assumes

- The test adapter, and ordinary Turbo, Action Cable, and notification dispatch.
- No overrides, nonlocal control transfers, or dynamic redefinition.
- The input classes from the tests are hypotheses, not exhaustive domains.

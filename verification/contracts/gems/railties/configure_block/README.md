# Application configuration blocks

The gem gives the application instance a block receiver for `configure`
only when configuration checking is on. The archived Railtie method
calls `instance_eval` with the block. The conformance checks that both
self and the argument are the receiver and the block runs once.

The signature leaves the result untyped. A class call, a different
receiver and an initializer with its own DSL get no type from this rule.
The application must keep the observed methods through boot.

## What Lean proves

`ConfigureBlock.lean` models a block as a function of its self and its argument, and `configure` as `instance_eval` of it.

- `the_block_sees_the_application`: for every app and every block, configure runs the block once, with self and the argument both the receiver.
- `configure_gives_the_block`: configure gives what the block gives.
- `agrees_sound`: the checker that `certify` asks about one run holds that the conformance saw the block run once with self and the argument the receiver.

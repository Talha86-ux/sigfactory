# Application configuration blocks

The gem gives the application instance a block receiver for `configure`
only when configuration checking is on. The archived Railtie method
calls `instance_eval` with the block. The conformance checks that both
self and the argument are the receiver and the block runs once.

The signature leaves the result untyped. A class call, a different
receiver and an initializer with its own DSL get no type from this rule.
The application must keep the observed methods through boot.

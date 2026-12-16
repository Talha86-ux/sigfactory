# Integration test readers

The runner creates a session and forwards missing names the session answers.
The contract names only `request` and `response`. Each needs a live Ruby
attribute reader of the same name on the session. The runner's forwarding
methods and session creation must still have their reviewed bodies.

The conformance uses its own Rack application. It checks both names before
a request, after a request, and after a reset. The results stay untyped
because the contract cannot tell which request ran before a read.

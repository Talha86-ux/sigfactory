# Integration test readers

The runner creates a session and forwards missing names the session answers.
The contract names only `request` and `response`, on the runner itself, so an
integration test and a request spec group, which both include it, answer them. Each needs a live Ruby
attribute reader of the same name on the session. The runner's forwarding
methods and session creation must still have their reviewed bodies.

The conformance uses its own Rack application. It checks both names before
a request, after a request, and after a reset, and once more on a class that
only includes the runner. The results stay untyped
because the contract cannot tell which request ran before a read.

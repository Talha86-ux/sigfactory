# Action callbacks

For a declared controller that takes a block in a before action, give
the block the instance as self. A request on an invented controller
checks the receiver. The return and the arguments stay untyped.

The page cache can pass a condition to an after action. Its own
conformance checks which of two hashes supplies the condition. Only
a direct subclass of the controller base with a wrapper that forwards
its rest arguments and adds a single inline proc gets a note. The
checker reads the note for the whole method, so another statement,
another option or a separate argument that might read self rules it out.
A proc in the caller's earlier hash keeps its original scope.

The certificate checks the block signature for each owner and the
path, line and text of every note against the selected wrappers.

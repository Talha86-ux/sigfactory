# Custom matchers

A top-level call on RSpec::Matchers names a method that examples can call.
The signature accepts the arguments and block and leaves the result untyped.
The reader checks the DSL methods in the helper process. It reads a literal
name from the spec without evaluating any spec code.

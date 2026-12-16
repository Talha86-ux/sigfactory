# Custom matchers

A top-level call on RSpec::Matchers names a method that examples can call.
The signature accepts the arguments and block and leaves the result untyped.
The reader checks the DSL methods in the helper process. It reads a literal
name from the spec without evaluating any spec code.

The declaration runs on the singleton class of one matcher. A helper
defined there belongs to that matcher. The match and failure message
wrappers call the user methods in an included module with the matcher
as self. The check uses a fresh matcher and never runs an app's spec.

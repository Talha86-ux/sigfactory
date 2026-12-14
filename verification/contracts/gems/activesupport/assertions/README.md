# The test helpers

The assertions of Minitest and Active Support that return true when they pass, the `setup` and `test` blocks of `ActiveSupport::TestCase`, and the application's own test classes on a Rails base test case.

## What it writes

- Each `assert_*` and `refute_*` method of `Minitest::Assertions` and `ActiveSupport::Testing::Assertions` whose body ends in `true`, or in a tail call to another such method, takes its required arguments as `top` and an optional message, and returns `true`. A plain alias of one, such as `assert_not_nil` for `refute_nil` in `ActiveSupport::TestCase`, counts too. A method with a `return`, or a name defined twice in its file, is left out.
- The collection assertions (`assert_match`, `assert_empty`, `assert_includes`, `assert_no_match`) are left out: the assertion call contract writes narrower signatures for them, after this one.
- `ActiveSupport::TestCase.setup` and `.test` take a block run on the test.
- `ActionDispatch::IntegrationTest`, and each Rails base test case that a test class of the application uses (`ActionController::TestCase`, `ActiveJob::TestCase`, `ActionMailer::TestCase`, `ActionView::TestCase`, `ActionDispatch::SystemTestCase`, `ActionCable::Connection::TestCase`), descend from `ActiveSupport::TestCase`. They get its assertions and test blocks, and none of the helpers each base adds.
- Each test class of the application on one of those bases, or on an application test case that reaches one, is declared with its superclass. A top-level class written in one of the application's own modules, such as `class GithubFetcher::RepoTest`, counts too, and that module is declared with it. A class written in several test files counts once, when every file names the same superclass.

Its report holds the assertion rows (`minitest`, `rails`), the test classes (`classes`), which later contracts read, and the base test cases with the file each stands on (`bases`).

## What it stands on

It reads whole locked files and derives what it needs from them, with no marker line:

- `lib/minitest/assertions.rb` and `lib/active_support/testing/assertions.rb`: the assertions and their tail calls.
- `lib/active_support/test_case.rb`: the plain aliases, and that `TestCase` is a `Minitest::Test` that extends `Declarative` and includes `Testing::Assertions`.
- `lib/minitest/test.rb`: that `Minitest::Test` includes `Minitest::Assertions`.
- `lib/active_support/testing/declarative.rb` and `setup_and_teardown.rb`: that a test block becomes a method and a setup block a before callback.
- `lib/action_dispatch/testing/integration.rb`, and the file of each base test case: that the class descends from `ActiveSupport::TestCase`. The file of a base is a part (`stands_on ..., part:`): a base of a gem the lock does not hold is left out, and a test class on it stops the contract.

Where one of these files does not say what the contract needs, the contract stops and writes nothing.

## Why it is right

`Assertions.lean` models a body as a finite chain of tail calls that ends in a literal. An earlier statement can fail, but cannot return normally on its own. `normal` proves that a normal return of a chain gives the literal at its end.

`certify` in `assertions.rb` reads each assertion from the written signatures and states, for its chain of tail calls, that a normal return gives the return type written for it.

## What it assumes

- Standard Rails testing mixins and callbacks.
- Spec guard permits test registration.
- No assertion overrides or nonlocal exits.
- Only normal return values.

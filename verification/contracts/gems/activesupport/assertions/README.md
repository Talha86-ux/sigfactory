# The test helpers

The assertions of Minitest and Active Support that return true when they pass, the `setup` and `test` blocks of `ActiveSupport::TestCase`, and the application's own test classes on a Rails base test case.

## What it writes

- Each `assert_*` and `refute_*` method of `Minitest::Assertions` and `ActiveSupport::Testing::Assertions` whose body ends in `true`, or in a tail call to another such method, takes its required arguments as `top` and an optional message, and returns `true`. A plain alias of one, such as `assert_not_nil` for `refute_nil` in `ActiveSupport::TestCase`, counts too. A method with a `return`, or a name defined twice in its file, is left out.
- The collection assertions (`assert_match`, `assert_empty`, `assert_includes`, `assert_no_match`) are left out: the assertion call contract writes narrower signatures for them, after this one.
- `ActiveSupport::TestCase.setup` and `.test` take a block run on the test.
- `ActionDispatch::IntegrationTest`, and each Rails base test case that a test class of the application uses (`ActionController::TestCase`, `ActiveJob::TestCase`, `ActionMailer::TestCase`, `ActionView::TestCase`, `ActionDispatch::SystemTestCase`, `ActionCable::Connection::TestCase`), descend from `ActiveSupport::TestCase`. They get its assertions and test blocks, and none of the helpers each base adds.
- Each test class of the application on one of those bases, or on an application test case that reaches one, is declared with its superclass. A top-level class written in one of the application's own modules, such as `class GithubFetcher::RepoTest`, counts too, and that module is declared with it. So does a class written inside such a module, such as `module ApplicationCable` around `class ConnectionTest`. A class three or more names deep, such as `Oauth::Client::MetadataDocumentTest`, counts when each middle name is an Active Record model of the application or a directory the autoloader makes a module, such as `Accounts::OutsideApps`. The signature reopens such a model without its superclass, which the model contracts give, so the file stands alone in a probe. A class written in several test files counts once, when every file names the same superclass. The route helpers a system test answers are the routes contract's ([routes](../../actionpack/routes/README.md)).

- An assertion is written only where the conformance saw it give `true`. One it did not see, and one whose tail call is to such an assertion, is left out and named in the report with the reason (`unobserved`).

Its report holds the assertion rows (`minitest`, `rails`), the test classes (`classes`), which later contracts read, the base test cases with the file each stands on (`bases`), and the assertions left out (`unobserved`).

## What it stands on

It reads whole locked files and derives what it needs from them. A class body holds no method, so it is read from the tree: a word counts only as a statement of the body of the class the contract names, never in a method, a block, a condition, or a comment.

- `lib/minitest/assertions.rb` and `lib/active_support/testing/assertions.rb`: the assertions and their tail calls.
- `lib/active_support/test_case.rb`: the plain aliases, and that `TestCase` is a `Minitest::Test` that extends `Declarative`, includes `Testing::Assertions`, and prepends `SetupAndTeardown`.
- `lib/minitest/test.rb`: that `Minitest::Test` includes `Minitest::Assertions`.
- `lib/action_dispatch/testing/integration.rb`, and the file of each base test case: that the class descends from `ActiveSupport::TestCase`. The file of a base is a part (`stands_on ..., part:`): a base of a gem the lock does not hold is left out, and a test class on it stops the contract.

Where one of these files does not say what the contract needs, the contract stops and writes nothing.

Two lines run in methods, so they are marker lines, and the bodies of their methods are on the reviewed list: `define_method(test_name, &block)` in `ActiveSupport::Testing::Declarative#test`, and `set_callback(:setup, :before, *args, &block)` in `ActiveSupport::Testing::SetupAndTeardown::ClassMethods#setup`. At run time they read the methods the test class already defines and its setup callback chain, which decide whether and when a block runs, never the test it runs on.

## What its conformance sees

`assertions_conformance.rb` runs on the archives: the locked gems the contract stands on, with the locked dependencies of Active Support and Action Pack, in a child Ruby with no application. It takes the list of assertions from the plan, as `tails.rb` resolves the candidates and aliases that the evidence blocks derived, and calls each one on an `ActiveSupport::TestCase` with an argument that passes. An assertion on the list with no passing argument in the conformance's table stops the run. It hands the contract what each one gave back (`returned`). It also checks on the loaded classes the structure that the contract reads from the class bodies: the superclass of `ActiveSupport::TestCase` and of `ActionDispatch::IntegrationTest`, its three mixins, that `Minitest::Test` includes `Minitest::Assertions`, that a test block becomes a method and a setup block a before callback, and that a failing assertion raises `Minitest::Assertion` and gives nothing back. A test class of its own runs a setup block and a test block: the conformance sees that the test block becomes a method, that the block runs on the test, that the setup block runs on the same test before it, and that a second test of the same name is refused. The contract is written for each of these, and the run stops where the conformance saw another value.

## Why it is right

`Assertions.lean` models a body as a finite chain of tail calls that ends in a literal. An earlier statement can fail, but cannot return normally on its own. `normal` proves that a normal return of a chain gives the literal at its end.

`certify` in `assertions.rb` reads each assertion from the written signatures and states, for its chain of tail calls, that a normal return gives the return type written for it.

## What it assumes

- Standard Rails testing mixins and callbacks.
- Spec guard permits test registration.
- No assertion overrides or nonlocal exits.
- Only normal return values.

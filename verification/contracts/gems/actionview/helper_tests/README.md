# Helper tests

Which helper module a test of Action View calls: `class MoneyHelperTest < ActionView::TestCase`, with or without `tests MoneyHelper`.

## What it gives

- `tests` with a module sets it as the test class's helper class. With none, `helper_class` takes the default from the test's own name: `determine_default_helper_class` asks `determine_constant_from_test_name` for the first constant, from the whole name inward, with `Test` taken off the last name, that is a module and not a class. So `MoneyHelperTest` gives `MoneyHelper`, `Admin::OrdersHelperTest` gives `Admin` where `Admin::OrdersHelper` is not there, and `CartTest` gives none where `Cart` is a class.
- `new` runs `include_helper_modules!` before it makes the instance. That adds the helper class to the test's helpers module with `helper`, which includes a module as it is, and includes the helpers module into the test class. So the test answers the helper's methods.
- The gem then reads each test, setup, and teardown block and def of a direct subclass of `ActionView::TestCase` with self as the test joined with that helper.

## What the gem ships

The contract writes no signature. It ships as a contract with `helper_tests "ActionView::TestCase"`: its premises are the eight methods of `by:`, and the gem reads the helper of a test only where the app holds the reviewed bodies of all of them. Elsewhere it reads such a test with no helper, and `sigfactory untyped` gives the reason, which names the method that the app holds another body of.

## What it stands on

- The marker lines of `stands_on` in the locked actionview, actionpack, and activesupport: `tests`, `determine_default_helper_class`, `helper_class`, `new`, `include_helper_modules!`, `helper`, `modules_for_helpers`, and `determine_constant_from_test_name`.
- `helper_tests_conformance.rb` runs on the locked archives of Action View and Action Pack. It makes tests of each kind from `ActionView::TestCase` (by its name, with `tests`, a name that leads to an outer module, and a name that leads to a class), and sees which helper module an instance of each includes, and that the instance answers the helper's method.

## What it assumes

- The test does not set `helper_class` itself, and calls `tests` with a constant written in its body or not at all. The gem leaves a `tests` with a symbol or a string out.
- No file of the app defines the methods above again.

## What Lean proves

`HelperTests.lean` models the bodies the contract stands on: `tests` sets the helper class, else `determine_default_helper_class` splits the test's name at `::`, takes `Test` off the end of the last part, keeps the constant when it is a module and no class, and else drops the last part and goes on; `include_helper_modules!` includes what that gives.

- `tests_comes_first`: a test that calls `tests` includes the module it names.
- `default_is_a_module`: for every app, a test that does not call `tests` includes a module of the app, never a class or a name the app does not define.
- `own_name_first`: when the test's own name, with `Test` taken off, is a module of the app, the test includes that module.
- `no_module_none`: when no path the name can lead to is a module of the app, the test includes none, and `a_class_is_passed_over` shows a class on the way.
- `agrees_sound`: the checker that `certify` asks about one run holds the module each test of the conformance included to the module the model gives for its name.

The theorems for every app rest on `propext` and `Quot.sound` alone; the checker of one run reads the names as Strings, whose characters bring in `Classical.choice`.
The contract gives no type, only the module a test is read with.

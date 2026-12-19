# Predicate matchers

RSpec's dynamic predicate matchers: `be_<x>`, `be_a_<x>`, `be_an_<x>`, and `have_<x>`.

## What the gem ships

The contract writes no signature itself. The gem ships the type (`answers`), and reads the names from the checked files.

- `RSpec::Matchers` answers each name it does not define in `method_missing`.
  A name of the form `be_<x>`, `be_a_<x>`, or `be_an_<x>` makes a `BePredicate` matcher, which calls `<x>?`, or `<x>s?`, on the value.
  A name of the form `have_<x>` makes a `Has` matcher, which calls `has_<x>?`.
  Any other name goes to `super`, and raises `NoMethodError`.
- The names are the ones the checked files call with no receiver, in these forms (`Outline.matchers`), less each name that a def the gem reads holds (a method of the app, a column, an enum value's predicate, a library's method, or a method of a signature), and less each name whose predicate no class or module the gem reads holds.
  A def answers ahead of `method_missing`, and another library's matchers, such as Capybara's `have_content`, come from that library.
  A name whose predicate no one holds may be a misspelling, so the checker still refuses it.
  Reflect is never asked: the gem reads the names on each run and keeps none in the facts.
- Each name gets `(*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped`.
  The matcher is untyped, since a module a group includes ahead of `RSpec::Matchers` can answer the same name with a def of its own and return another object.

## What it stands on

- The marker lines of `stands_on` in the locked rspec-expectations: `method_missing` makes a `BePredicate` for a name that `BE_PREDICATE_REGEX` matches, and a `Has` for one that `HAS_REGEX` matches.
- `predicate_matchers_conformance.rb` runs in the shop. It calls each form on an object that includes `RSpec::Matchers`, and notes the matcher's class, that each matcher calls its predicate, that the object responds to the names, and that another name raises `NoMethodError`. The contract stands only when it saw the answers in `SEEN`.

## What it assumes

- No code of the app defines `method_missing` on `RSpec::Matchers` or on a module a group includes.

## What Lean proves

`PredicateMatchers.lean` models method_missing on a name as a list of characters, so no String is involved.

- `be_names_make_a_be_predicate`, `have_names_make_a_has`, and `other_names_raise`: for every app and every rest of a name, a `be_` name makes a BePredicate, a `have_` name a Has, and a name with neither prefix raises.
- `articles_are_dropped`: `be_a_` and `be_an_` call the predicate of the rest.
- `agrees_sound`: the checker that `certify` asks about one run holds what each form the conformance called made to the model.

The type it gives is untyped, and the conformance sees which names the library answers.

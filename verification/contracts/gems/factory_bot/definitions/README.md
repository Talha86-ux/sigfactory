# Definitions

What FactoryBot's definition files say: `FactoryBot.define`, `factory`, `trait`, `transient`, the attributes, and the callbacks.

## What the gem ships

The contract writes no signature itself. The gem ships its types (`gives` and `answers`), and Reflect names the attributes.

- The self of each block is in the type of the method that takes it, as a block self binding.
  `FactoryBot.define` runs its block on a `FactoryBot::Syntax::Default::DSL`.
  `factory` and `trait`, on the DSL and on the proxy, and `transient`, run theirs on a `FactoryBot::DefinitionProxy`.
  `initialize_with` runs its block on a `FactoryBot::Decorator::AttributeHash`, and `before`, `after`, and `callback` run theirs on a `FactoryBot::SyntaxRunner`, with the built object and the evaluator, both untyped.
- The proxy answers each name it does not define in `method_missing`.
  With no argument or a nil one, it declares an attribute, whose block runs later on the factory's evaluator, a subclass of `FactoryBot::Evaluator`.
  With a hash, it declares an association when the hash has the key `factory:`, and raises when it has not.
  With any other first argument, it raises `NoMethodError`.
  So each such name gets `(?nil, *untyped) ?{ (untyped) [self: ::FactoryBot::Evaluator] -> untyped } -> untyped | (::Hash[untyped, untyped], *untyped) -> untyped`, and a call such as `caption "text"` is refused, as FactoryBot refuses it.
  A hash without `factory:` is not refused: only its keys say so.
- The names are the ones Reflect reads (the expansion `factory_attributes`): every name that a file under the paths FactoryBot reads definitions from (`FactoryBot.definition_file_paths`) calls with no receiver, less the names the proxy answers with a def in the booted app.
  Reflect reads the files as text and never loads them.
  A wider list is still true: the proxy answers any name.
  A name that is not a column or a method of the factory's model is not refused, since FactoryBot does not refuse it when it reads the definition.
- An attribute's block runs on the evaluator, which answers the factory's attributes with methods it makes when it builds. Those methods have no signature, so a call of one in the block, such as `"#{name}!"`, is still refused on `FactoryBot::Evaluator`.
- The blocks of `sequence`, `to_create`, and `add_attribute` keep the self of the block around them.

## What it stands on

- The marker lines of `stands_on` in the locked FactoryBot: `define` runs its block on a new DSL; `factory` on the DSL runs its block on a new proxy, and runs each child factory's block the same way; a `Trait` runs its block on a new proxy; `transient` runs its block on a new proxy; `method_missing` declares an attribute, declares an association, or raises; `association` raises with a block; an attribute's block runs with `instance_exec` on the evaluator, whose class is a subclass of `FactoryBot::Evaluator`; `initialize_with`'s block runs on the attribute hash decorator; a callback's block runs on the syntax runner.
- The lines of the locked Active Support that make the `delegate` line of `before`, `after`, and `callback` into methods.
- `definitions_conformance.rb` runs in the shop. It defines factories of its own over a plain Ruby class, builds them, and notes the class of self in each block and what the proxy does with no argument, a nil, a hash with `factory:`, a string, and a hash without `factory:`. The contract stands only when it saw the answers in `SEEN`.

## What Lean proves

`Definitions.lean` models the self of each block as the marker lines run it, the proxy's method_missing on the first argument and a block, and the type the contract writes for a name it answers.

- `every_declaring_call_is_accepted` and `a_refused_call_raises`: for every app, each call that declares an attribute or an association is one the written type accepts, so a refused call is one that raises.
- `a_hash_without_factory_is_accepted`: a hash without the key factory is accepted and raises, since only the hash's keys say so.
- `agrees_sound`: the checker that `certify` asks about one run holds the self the conformance saw in each block, and what each first argument did, to the model.

## What it assumes

- No code of the app defines a method on `FactoryBot::DefinitionProxy`, `FactoryBot::Syntax::Default::DSL`, or `FactoryBot::Evaluator`. A name the booted app defines on the proxy is left out, and the gem withholds a type where the app holds another def.

Every type it gives is a class of FactoryBot or untyped, which the conformance sees.

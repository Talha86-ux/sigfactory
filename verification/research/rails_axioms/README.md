# Rails API axioms: research scripts

These scripts back the journal entry [Which Rails axiom moves a type, and which moves a rename?](../../../docs/research/2026-12/17.md#which-rails-axiom-moves-a-type-and-which-moves-a-rename). They measure; they change no file of `lib/` and no committed fixture.

| File | What it does |
| --- | --- |
| `receiver_kinds.rb` | Runs in a booted copy of the shop fixture. Prints the class of the result of each spawn method for five kinds of receiver. |
| `spawn_overlay.rb` | Writes `sig/r5_spawn.rbs` into a checked copy of an app: the spawn rule for every model, skipping members the generated RBS already declares. |
| `compare.rb` | Compares two `scarp check --format=json --calls` documents: call kinds, calls with a typed result, and each new or lost diagnostic. |
| `loss.rb` | For each untyped call, the first call of its receiver chain that has a typed receiver and an untyped result. |
| `blocker_roots.rb` | The same for each "the receiver is untyped" rename blocker of `verification/targets/renamable.rb`. |
| `factory_facts.rb` | Runs in a booted app with FactoryBot. Prints each factory's build class, its constructor, its `to_create`, and the traits that change either. |
| `factory_facts_overlay.rb` | Rewrites the strategy methods of `FactoryBot::Syntax::Methods` in a copy of an app's signatures: one overload for each factory name, from the lines of `factory_facts.rb`. |
| `swap_noted_calls.rb` | Puts the calls of a scarp run over the noted texts into the `compiled/calls.json` that `renamable.rb` reads, so tydy sees the calls of the changed signatures. |
| `derived.rb` | Counts the result and parameter slots of the app's own methods that a run typed, from its `facts.json` and `results.json`, with the difference from a base run and the methods that changed. Every slot counts in the denominator, also where the run made no decision. |
| `shop_run.rb` | Copies the shop fixture with its database, removes its own signature files, turns on types from bodies, and runs `facts` and `rbs` from a given checkout. Keeps `facts.json` and `results.json`. |
| `shop_slots.rb` | Counts the results and parameters of the defs written under the shop copy's `app/`, found with Prism, from a `shop_run.rb` folder, with a base folder to compare. `REASONS=1` prints the decision for each def. |
| `gem_run.sh` | Runs `sigfactory facts`, `rbs`, and `checked` from a checkout in a booted app copy, then scarp with calls over the noted texts, and keeps what the other scripts read. |
| `SIGFACTORY_RESPOND_TO=1` | Turns on the research rule `FormatArms` (lib/sigfactory/format_arms.rb) for a `gem_run.sh` run: a def that ends with `respond_to` takes the union of its arms. |
| `rails_axioms_overlay.rbs` | The return types of `redirect_to`, `render`, `head`, and `errors.add` as one RBS file, which the first experiment laid over an app before they became shipped contracts. Declaring a library class in an app's file makes sigfactory leave that class's skeleton out, so other members of the class go missing: measure shipped contracts, not this file. |
| `dispatch_edges.rb` | Lists each call that Rails dispatches to a job's `perform` or to a mailer's action, with the argument types the checker gave. |
| `roots.rb` | Follows each untyped result of an app's own method, from a run's `facts.json` and `results.json`, through the app's other untyped methods to its root, and counts the roots. `--list` prints each method with its root. |
| `SIGFACTORY_RELATION_READS=1` | Adds the methods that read a relation's records (`to_a`, `count`, `size`, `any?`, ...) to the registry, on the condition that no scope groups the relation (`Registry::RELATION_READS`). |
| `SIGFACTORY_UNSAVED_BODIES=1` | The rounds read the code that runs before a row is written with self a record that may not be saved, as `sigfactory check` does, and a model's own `to_param`, `to_key`, and `to_partial_path` are among that code (`Unsaved::FRAMEWORK_READS`). |
| `SIGFACTORY_UNSAVED_TO_PARAM=1` | The `_Unsaved` interface of a model with its own `to_param` adds it with nil; the model keeps the type the rounds decided. |
| `SIGFACTORY_MODULE_VARIABLES=1` | A module's instance variable takes the writes that can land on its hosts' objects, with nil, where one class mixes the module in along one path (`Results.variables`, `hosted`). `gem_run.sh` takes `APP_RUBY` for an app that names another Ruby. |
| `SIGFACTORY_CURRENT_ATTRIBUTES=1` | The reader of a CurrentAttributes attribute gives every resolved write of it with nil, where no write can come in that the checker does not show (`CurrentAttributes`). A call of `attributes` whose value is only read (the receiver of a reading method of Hash, an operand of `||`, `&&`, or parentheses that are themselves read, or a local whose every use is such a read) does not count as a way in. |
| `SIGFACTORY_CLASS_METHODS=1` | With `SIGFACTORY_CLOSED_WORLD=1`, the parameters of the app's public class methods take every call of the name, on the class, on a class that inherits it, or on a relation or collection proxy of a model whose class answers the name with the method (`Parameters` names one `self.name`). An instance variable that may be nil where it is passed keeps the parameter untyped, since a guard's note comes after the rounds. |
| `SIGFACTORY_PERMITTED_PARAMS=1` | The mass assignment methods of a model (`new`, `create`, `update`, `assign_attributes`, ...) take `ActionController::Parameters`. |

## Steps

The inputs are the `gem-<target>` artifacts of a Targets run. Their `own/app` folder is the app with the signatures of the last stage.

```sh
# Run from the checkout, in its bundle (Ruby 4.0), with scarp on PATH.
cp -r <artifact>/own/app /tmp/axiom/checked
(cd <artifact>/own/app && scarp check --format=json --calls --severity-level=hint --output=/tmp/axiom/base.json)
bundle exec ruby verification/research/rails_axioms/spawn_overlay.rb /tmp/axiom/checked
(cd /tmp/axiom/checked && scarp check --format=json --calls --severity-level=hint --output=/tmp/axiom/after.json)
ruby verification/research/rails_axioms/compare.rb /tmp/axiom/base.json /tmp/axiom/after.json
ruby verification/targets/renamable.rb /tmp/axiom /tmp/axiom-renames --tydy <tydy checkout>
```

`renamable.rb` runs tydy with tydy's own Gemfile. In one run it rewrote the `Gemfile.lock` of the checkout it ran from. Run it from a separate copy of the checkout (for example `git worktree add`), so the run cannot change a working tree that holds other changes.

### FactoryBot strategies, with the tests checked

This needs a booted copy of the target, as `verification/targets/gem_app.sh` makes, with `types_from_bodies`, `check_templates`, and `check_tests` on in `config/sigfactory.rb`, and `sigfactory facts`, `sigfactory rbs`, and `sigfactory checked <run>/compiled` run there (`RAILS_ENV=test CI=true`).

```sh
bin/rails runner <checkout>/verification/research/rails_axioms/factory_facts.rb > /tmp/axiom/factories.tsv
# <run>/checked: a copy of the app with <run>/compiled/Steepfile.
# /tmp/axiom/noted: the same copy with <run>/compiled/noted laid over its files.
(cd /tmp/axiom/noted && scarp check --format=json --calls --severity-level=hint --output=/tmp/axiom/base.json)
ruby verification/research/rails_axioms/factory_facts_overlay.rb /tmp/axiom/noted /tmp/axiom/factories.tsv
ruby verification/research/rails_axioms/factory_facts_overlay.rb <run>/checked /tmp/axiom/factories.tsv
(cd /tmp/axiom/noted && scarp check --format=json --calls --severity-level=hint --output=/tmp/axiom/after.json)
ruby verification/research/rails_axioms/compare.rb /tmp/axiom/base.json /tmp/axiom/after.json
ruby verification/research/rails_axioms/swap_noted_calls.rb <run>/compiled /tmp/axiom/after.json
ruby verification/targets/renamable.rb <run> /tmp/axiom-renames --tydy <tydy checkout>
```

For the base count of renames, make a second run folder without the overlay and swap in `base.json`.

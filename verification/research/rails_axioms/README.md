# Rails API axioms: research scripts

These scripts back the journal entry [Which Rails axiom moves a type, and which moves a rename?](../../../docs/research/2026-12/17.md#which-rails-axiom-moves-a-type-and-which-moves-a-rename). They measure; they change no file of `lib/` and no committed fixture.

| File | What it does |
| --- | --- |
| `receiver_kinds.rb` | Runs in a booted copy of the shop fixture. Prints the class of the result of each spawn method for five kinds of receiver. |
| `spawn_overlay.rb` | Writes `sig/r5_spawn.rbs` into a checked copy of an app: the spawn rule for every model, skipping members the generated RBS already declares. |
| `compare.rb` | Compares two `scarp check --format=json --calls` documents: call kinds, calls with a typed result, and each new or lost diagnostic. |
| `loss.rb` | For each untyped call, the first call of its receiver chain that has a typed receiver and an untyped result. |
| `blocker_roots.rb` | The same for each "the receiver is untyped" rename blocker of `verification/targets/renamable.rb`. |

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

`renamable.rb` runs tydy with tydy's own Gemfile. In one run it rewrote this checkout's `Gemfile.lock`. Restore that file with `git checkout Gemfile.lock` after each run.

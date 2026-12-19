---
name: sigfactory-soundness-hunt
description: Hunt for soundness holes in sigfactory, where the type it writes does not hold a value the code gives at run time, and keep each one as a case in test/probes. Use to work the review queue of merged changes, to attack a typing rule's premises, or to add or run bin/probe cases.
---

# Hunt for soundness holes and keep them as probes

Work from the sigfactory root. Read [the repository instructions](../../../AGENTS.md) and [the known counterexamples](../../../test/probes/README.md). The head of `bin/probe` has the case form, and the head of `bin/probe-variants` has the catalog.

## What counts

sigfactory's rule is that a type is exact or `untyped`, never close. A hole is a run-time value that the written type does not hold. A hole is worse than a miss: `untyped` is always sound, so a change that leaves more `untyped` is never a hole.

`bin/probe` gives one verdict for each case and checker:

| Verdict | Meaning |
|---|---|
| `ok` | the type holds the value |
| `HOLE` | it does not: a counterexample |
| `untyped` | nothing to check; sound |
| `typed` | the case gives no expression to check with |
| `raised` | the expression raised, so there is no value |
| `error` | sigfactory failed or wrote no such target |

A union with `nil` is sound when the run gives `nil`. Read the value before you call a row a hole.

## 0. Take a change

The queue of this skill is `review`: merged pull requests whose new types still wait for a check after merge (the label `review: soundness`, which `bin/review-pending` lists). Take one so no other agent checks the same change:

~~~sh
bin/queue review next             # the oldest merged change nobody holds
bin/queue review claim NUMBER     # hold it
~~~

The head of `bin/queue` gives the options. With the queue empty, hunt on main itself: take a family of `test/probes/` and attack the rules it reaches.

## 1. Read the change

Find the rule that the change adds or widens. For each type it now writes, write down its premises: what must be true at run time for the type to hold. Typical premises:

- Who can replace the method that the type reads: a reopening, `define_method`, an alias, `prepend`, `extend` on one object, a singleton method, a refinement, a string given to `eval`, `class_eval`, or `instance_eval`.
- Who can write the instance variable: another method, a module mixed in later, `instance_variable_set` and its spellings, a block that runs on the object, a revived object (`Marshal`, `YAML`), a subclass.
- Which calls the rule counts: a call through `send`, `public_send`, `method(...).call`, `bind_call`, `Symbol#to_proc`, a constant alias (`D = C`, `::Object::C`), or a class found by name.
- Which control flow it follows: `break` and `next` in a block, `rescue`, `ensure`, `retry`, an early `return`, a callback that rolls back.
- Which library behavior it takes as given: the type a library method returns for each argument, a hook that runs first, a value the library replaces.

A rule that types only a listed set of shapes (an allowlist) is easier to check: check that every shape outside the list stays `untyped`, then attack the shapes on it.

## 2. Attack each premise

1. Start with the catalog. `bin/probe-variants` writes one case for each known way that code elsewhere can replace a method or write a variable:

   ~~~sh
   ruby bin/probe-variants --source seed.rb --target Owner#name [--ivar @x] > /tmp/v_cases.rb
   bundle exec bin/probe --ref BRANCH --base main /tmp/v_cases.rb
   ~~~

2. Then write your own cases for the premises the catalog does not reach. Look at the folders of `test/probes/` for the families found so far, and try each family's shapes on the new rule. A shape that broke one rule often breaks the next one.
3. Keep each case small: invented code, one class or two, one run-time expression. A case is `[name, source, expression, target]`, where the target is `Owner#method`, `Owner.method`, or `Owner@ivar`:

   ~~~ruby
   CASES = [
     ["G prepend", "module M\n  def x = \"s\"\nend\nclass C\n  def x = 1\n  prepend M\nend\n", "C.new.x", "C#x"],
   ].freeze
   ~~~

4. A hole that needs a booted Rails app (an association, a callback, an RSpec group) goes in a file that sets `SHOP`, which runs its cases in one copy of the fixture shop. Write the value as a literal of Ruby's own classes, or as `Instance[%w[...]]` with the ancestors of an app class. `test/probes/README.md` has the form.

## 3. Confirm at run time

`bin/probe` runs the expression in a fresh Ruby and checks the value with RBS's own run-time type check. Before you report a hole:

- Run the case on the change and on its base. `--base REF` prints only the verdicts that differ:

  ~~~sh
  git fetch origin main && git branch -f main origin/main
  bundle exec bin/probe --ref BRANCH --base main /tmp/my_cases.rb
  bundle exec bin/probe --base main test/probes/KIND/casesN.rb
  ~~~

- Run both checkers. `bin/probe` runs Steep and scarp unless `--checker` names one, and they can differ.
- Sort each hole: new in the change (a regression), or already on main (a known hole that the change did not close).

## 4. Keep the case

Every counterexample becomes a case in `test/probes/`, also one that main still fails. CI's `probes` job runs every case on each change and its base, and fails only where a `HOLE` or an `error` is new, so a known hole does not block other work, and a change that closes it shows the case as gone.

1. Cut a branch from the newest main.
2. Add the case to a file of its kind, `test/probes/<kind>/casesN.rb`, or start a new folder for a new kind. Start the file with a comment that says what the cases attack.
3. Run the file with `--base main` as in step 3.
4. Collect the cases of one hunt in one branch and hand them on in one pull request. A branch that only adds cases changes no output of the gem.

## 5. Report

Tell the author of the rule, with each hole: the case name and file, the source, the type sigfactory wrote, and the value the run gave. A hole found after a change merged is fixed forward on main by the author of that change, and the case in `test/probes/` shows when it is gone.

## 6. End the hold and take the next one

- No new hole: `bin/queue review done NUMBER`, which takes the label off, with a note of what you attacked and the branch of new cases.
- A new hole: keep the label, so a release waits for the fix, and end your hold with a note that names the cases. The author fixes forward; check the fix as a new item when it merges.

Then go back to step 0 and take the next item. Stop when the queue is empty and the hunt on main finds nothing new in a family you chose, or when you cannot go on: then give the item back with a note on where you stopped.

## Traps

- `--base main` reads your local `main` branch. Update it first (`git fetch origin main && git branch -f main origin/main`), or the base is stale and old holes look new.
- `--ref` with an old commit and a `SHOP` file can fail, because the shop case loads this checkout's `test/test_helper.rb` with the old `lib/`. Test an old commit from a worktree (`bin/worktree REF`) with the new `bin/probe` copied in and a fresh `SIGFACTORY_PROBE_CACHE`.
- The row cache sits in `~/.cache/sigfactory/probe` by default. Keep it on the local disk: a cache of many small files on a network folder is slow and can hit the folder's file limit.
- A `SHOP` case finds its row by `Owner#name`. Rows that sigfactory names itself, such as an RSpec group, take a `*` in the owner (`Sigfactory::Specs::Group*L8#y`, the group opened on line 8).
- A case that raises gives `raised`, not `HOLE`. Make the expression return the value the type reads.

## Improve this skill

After the hunt, follow [Keep a skill current](../README.md#keep-a-skill-current): add each new family of holes to the premises in step 1, add each shape that `bin/probe-variants` should try to its catalog, and add the traps you hit.

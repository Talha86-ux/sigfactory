---
name: sigfactory-allowlist-rule
description: Add a typing rule to sigfactory as an allowlist, behind a default-off switch, for a shape of the app's own code that keeps many slots untyped (a render outside an action, a helper's render(*args), `@x ||=`), and show the slots it frees. Use when you take an issue of the `rule` queue, or a top row of the cause table that no library contract can fix.
---

# Add a typing rule as an allowlist

Work from the sigfactory root. Read [the repository instructions](../../../AGENTS.md); its Layout says which pure module decides each kind of type, and a new rule goes into the module whose question it answers. A library method with no type is [sigfactory-rails-contracts](../sigfactory-rails-contracts/SKILL.md)' work, not this one's.

A rule types a shape only where every way the code can run is one you listed and proved. Everything else stays `untyped` with its reason. Removing bad shapes one at a time, as each counterexample comes in, does not converge: each review finds another. Listing the good ones does.

## 1. Choose the work

- The queue of this skill is `rule`: open issues labelled `queue: rule`, each one cause of the cause table with its slot count.

  ~~~sh
  ruby bin/queue rule next --claim --as NAME   # exits 3 when nothing is free
  ~~~

  If it exits 4, the token may not write the claim comment: stop and tell your user what it printed, and never work on an item without a claim that succeeded. The head of `bin/queue` has the rest: extend a hold, give an item back, finish it.
- With no issue, start from the cause table of the latest Targets run on main (`kpi.slots.causes` in a `numbers-*` artifact, written by `verification/targets/slots.rb`): take the cause with the largest `freed_alone` whose reason is a rule's refusal in the app's own code, not `library method with no type`.

## 2. Group the sites first

- From the reasons in the `untyped.jsonl` of the `signatures-*` artifacts, or from `bin/typediff --reasons RESULTS`, list where the slots of the cause come from, grouped by shape: the code around the site, who calls it, and how. Post the grouping on the issue, as counts and shapes in invented names, before you write code. It often shows that one or two sites hold most of the slots.
- Follow each freed slot to the reason it would stop at next. A slot whose only blocker is this cause frees; a slot with a second cause behind it frees nothing until that cause goes too. Name that next cause now, so the gain you expect is honest.

## 3. Write the allowlist

- Enumerate every way into the code the rule types. For a method, that is every call of its name anywhere in the checked texts, not only the calls in the defs of its own class. Each of these must either be on your list and proved, or keep the slot untyped with a reason:
  - a block in the class body (`before_action { ... }`, `rescue_from X do ... end`), a lambda in a constant, a module the class includes, a superclass's or another class's def, a template;
  - a call by a computed name: `send`, `public_send`, `__send__`, and a method object from `method`, `instance_method`, and the rest.
- Read those lists from `lib/sigfactory/closed_world.rb` (`ClosedWorld::SENDS`, `METHOD_OBJECTS`, `BODIES`, `STRING_EVALS`) and literal values from `lib/sigfactory/literal.rb`. A rule with a list of its own disagrees with the others somewhere, and the place they disagree is a hole.
- Refuse narrowly. A send by a computed name on an unrelated receiver, such as a model, does not reach a helper; refusing every helper for it frees nothing in the app the rule was for. Check each refusal against the grouping of step 2.
- Every slot the rule leaves untyped keeps a reason a reader can act on. `sigfactory untyped` prints it, and the cause table counts it.

## 4. Put it behind a switch

- Read the switch with `ENV["SIGFACTORY_<NAME>"] == "1"` and add the name to `Workspace::KEYED_SWITCHES`; `test/workspace_switches_test.rb` fails on a switch that is not there. Default off means the default output does not change, so the change is low risk.
- Test each shape the rule types, and each way in from step 3 as a case that must stay untyped. A test of the pure module with invented code is faster than a fixture run.

## 5. Attack it before you hand it on

- Write the ways code elsewhere can replace the method or write the variable, and run them:

  ~~~sh
  bin/probe-variants --source SEED.rb --target 'Owner#name' > /tmp/variants_cases.rb
  SIGFACTORY_<NAME>=1 bundle exec bin/probe /tmp/variants_cases.rb
  ~~~

  Compare the HOLEs with the switch on against main on a seed where the rule does not apply (`bin/probe --env SIGFACTORY_<NAME>=1 CASES.rb`, then the same seed with the rule's shape removed on main): a way that replaces the method is a HOLE on main too wherever the method is typed (`test/probes/variants/`), so the gate fails only on a HOLE that is new. `bin/probe-variants` replaces the method and writes the variable; it writes no call that hands the method a value. For a rule that types parameters, add those ways yourself, in another class with the name computed: a send with one value, a splat, a keyword splat, and a method object called with a value.
  Keep each case that matters under `test/probes/` ([its README](../../../test/probes/README.md)), and run the known ones against main: `bundle exec bin/probe --ref BRANCH --base main test/probes`. [sigfactory-soundness-hunt](../sigfactory-soundness-hunt/SKILL.md) has the verdicts and the form.
- Run the checks CI runs: `bundle exec steep check`, `bundle exec scarp check --severity-level=hint` (CI fails on a hint), `bundle exec rbs-inline --output=sig/generated lib` with no diff left, and `bundle exec bin/test`.

## 6. Show the slots it frees

- Measure on Targets, off and on at one commit: the normal main run is the off side, and a dispatch with the `switches` input is the on side, kept apart as `<ref>/with-<switches>` (`verification/targets/README.md`):

  ~~~sh
  gh api -X POST repos/meganemura/sigfactory/actions/workflows/targets.yml/dispatches \
    -f ref=BRANCH -f 'inputs[switches]=SIGFACTORY_NAME=1' -f 'inputs[targets]=["writebook"]'
  ~~~

  The run's page compares it with the last main run. To see the types before you push, run `sigfactory rbs` with types from bodies on a copy of an app (or of a plain project), once with the switch unset and once with it set to 1, then compare:

  ~~~sh
  bin/typediff OFF/.sigfactory/results.json ON/.sigfactory/results.json
  ruby verification/targets/slots.rb ON/.sigfactory/results.json /tmp/slots-on
  ~~~

  For a plain project, `bin/typediff --base main --head BRANCH DIR` with the switch exported does both sides.
- Report typed slots per app before and after, the count of the cause before and after, and the next cause the freed slots stop at. A gain of zero is a result: say it on the issue before handing on, with the next cause, so the next rule starts there.
- A switch can move a member it does not decide: the rounds read the previous round's types, so a new type changes the next round's input and the loop can stop on another round. Explain each such move, and check that the new type holds every write the code makes.

## 7. Hand it on and take the next one

- Add a file under `changelog/unreleased/` named after the branch (`changelog/README.md`), and put the work on your one open pull request as its own commits (open it with the first item, and a new one only after it merges). Add to its description `Closes #NUMBER` with the grouping, the off/on numbers, the cases that stay untyped, and the risk, and end the hold:

  ~~~sh
  ruby bin/queue rule done NUMBER --as NAME --note "PR #N: +S slots with the switch on; next cause: ..."
  ~~~

- Go back to step 1. Stop when `bin/queue rule next` exits 3, or when you cannot go on; then give the item back with `release` and a note on where you stopped.

## Traps

- A rule that only walks the defs of the class misses the callers that matter: class-body blocks, `rescue_from` blocks, included modules. Each was a real counterexample.
- A freed slot falls to the next cause. All 147 slots one rule freed stopped at a helper's `render(*args)` with no literal template name, and the app gained nothing until a second rule settled that.
- A helper that no Ruby or view calls by name is not a reason to refuse every page; a caller you cannot see is a reason only when something could call it by a computed name.
- `probe.accepts ... as:` passes for `untyped`. Show a type by refusing it as a wrong class.
- Fixtures, tests, probes, and the issue use invented names. Write no real app's names, code, or schema.

## Improve this skill

After the work, follow [Keep a skill current](../README.md#keep-a-skill-current): add each way into the code a review found that step 3 does not list, each refusal that was too wide, and each trap with its way out.

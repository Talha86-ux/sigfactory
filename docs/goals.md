# Goals

## The goal

A person who develops a Rails application adds sigfactory, and the application can be type checked and refactored with almost no signature written by hand.

Two things must be true for that, and they are the goal:

1. **The check tells the truth.** `sigfactory check` runs on the application with Steep or scarp, and every line it prints is a real fault of the code or a real gap in what the application states. A type sigfactory writes is exact or `untyped`, never close. A false "may be nil" is a bug of sigfactory, even when the type that caused it is right.
2. **Almost nothing is left for a person to write.** A refactoring tool that renames a method only where the types prove every call that reaches it can rename nine of ten of the application's methods, with the signatures sigfactory wrote and nothing else. What stays `untyped` is listed with its reason, and the few types a person can add are listed in the order of how much they settle.

The goal is Rails first. A plain Ruby project, a library's new release on the day it comes out, and a 1.0 release come after the yardstick below passes 80% on the targets.

## Where types come from

A type comes from one of four places. Each is exact or leaves the slot `untyped` with its reason.

1. **The booted application's facts.** Columns, associations, enums, routes, the classes and modules of the application's code and where each method is defined. Reflect reads them in the booted application.
2. **Contracts on library methods.** A contract says what a public method of a library takes and returns, in the words of the application's facts. sigfactory ships a contract only where it stands on the method bodies the application's lock holds ([the premise sigfactory adds](#the-premise-sigfactory-adds)).
3. **The application's own code, in the order it depends on itself.** Once the facts and the contracts type some values, the checker types more: the result of a method from its body, an instance variable from what is written to it, a parameter from what every caller passes. Each newly typed method types the code that calls it. sigfactory asks the checker, writes what it settled, and asks again until nothing changes. A type is written only where every way into it is seen: an instance variable only where every read follows a write, a parameter only where every call is seen and every argument is typed.
4. **A person, for what no code says.** Data from outside the application (parsed JSON, a value a request carries) and a name made at run time. sigfactory reports the place a type was first lost (its root) and how many calls and methods a type there would settle, so a person writes the few that matter most.

The templates are part of the application's code. A method a template calls, and a value a template reads, count as calls the checker must see.

Three things never give a type:

- running the application's tests, or watching it run in production;
- how a body uses a value ("it calls `downcase`, so it is a String");
- a rule that asks the application to be written another way.

## The ideal

This works for any application, on any release of Rails and of its other gems.
For that, sigfactory holds no signature files for gems, and it does not change when a library has a new release.
It holds a small set of axioms and a way to derive the rest from them, on the application's own machine:

- **Axioms.** What Ruby's core and its standard library do, as the signatures that come with RBS itself say, and rules that give the type of a piece of code from its shape: a reader, a delegation, a lookup in a table. Each rule is proved once in Lean, for every code of that shape.
- **Facts.** What the booted application and its locked gems are.
- **Theorems.** The application's signatures. Each one follows from the axioms and the facts, with evidence that a second person or agent can check.

In this picture nothing is about one gem or one version, so the same sigfactory serves every application.

### Where the ideal stops

Ruby's core does not say that the keys of `where` are the columns of a table.
That meaning is in the code of Rails, behind metaprogramming, and a small set of shape rules does not reach it.
Measured on 2026-12-14 on the four locks of the shop, CodeTriage, Lobsters, and Writebook: the contracts read 326 bodies of 278 library methods.
Read with Prism, 23 of the bodies only return a value or forward one call. 83 are small: 5 calls or fewer, with no block and no `super`. 220 are larger, or use `define_method`, `class_eval`, or `send`.
A small body still takes its type from the methods it calls, so the 23 are what shape rules settle alone.

### The premise sigfactory adds

sigfactory adds one kind of axiom that the ideal does not have: **what a part of the public API of Rails means**.
A contract states it, such as "the keys of `where` are the columns of the model's table", with a Lean model of the rule.
This is knowledge of Rails, and sigfactory holds it. The public API changes slowly and with notice, so this knowledge does not follow each release.

Four rules keep the work near the ideal:

1. **A contract is about the public API.** It says what a public method takes and returns in the words of the application's facts. It does not say how Rails writes the method.
2. **The application's own gems decide whether a contract applies.** A contract is keyed on the method bodies it stands on, never on a gem version. Where the application's lock holds another body, or the application or a gem puts another method ahead of it, or the application writes what the method reads, the type becomes `untyped`. It never becomes wrong.
3. **Reading the internals is a grade, not a gate.** A conformance shows the behavior for the inputs it tried. A body of an internal method that a person or an agent read against the contract moves the claim toward every input. So does a shape rule, by machine, wherever the code has a shape it knows. A contract with neither still applies when its conformance passes, and its record says which grade it has.
4. **What has no contract stays exact in shape and `untyped` in type.** A gem that no contract names gets its classes, modules, and methods from the booted application, with `untyped` for what is not known.

A conformance writes only what it made: a database in memory, tables of its own in a database that the run names, and the output folder. It does not read or write the application's data.

A user's machine runs no conformance and no Lean (decided 2026-12-14). Both run where sigfactory is built. On the user's machine sigfactory reads the bodies in the application's lock as text and compares their digests with the bodies a contract was checked for. A method written in C and a value a database returns are keyed on the Ruby and on the adapter; the application's configuration, schema, and routes are facts read from the booted application.

[The verification plan](../verification/PLAN.md) says which of these rules the pipeline holds today.

## The yardstick

The [Targets workflow](../.github/workflows/targets.yml) runs the released gem on each target application three times a day and keeps the numbers on the `targets` branch. Progress is these numbers, compared between two runs:

1. **Renamable methods.** The share of the application's methods that the refactoring tool renames with sigfactory's signatures alone. Reported twice: of all methods, and of the methods whose name is not fixed from outside the code (`initialize`, a hook a library looks up by name, an action that Rails reaches without its name being spelled: a resources route, a route that does not name the action, a template it renders by default). A name the application spells itself, such as a literal, a `&:name` block, or a route that names the action, is not fixed: the tool can edit the spelling. The tool searches what a person's clone of the application holds, templates included. The goal is 90% of the second.
2. **Why the others are refused,** each method under the first reason that applies: no type (sigfactory's to remove), a file the checker did not read (templates, files outside the Steepfile), a type that is there but too wide, a name fixed from outside.
3. **Untyped calls,** grouped by their root, with the share the top roots cover. The goal is that a few roots, which only a person can type, cover most of what is left.
4. **Check lines,** and for each change of sigfactory, every new line graded true or false. The goal for false lines is zero.

A new contract, rule, or check starts from a count on the targets of what it would type or remove. A change that moves none of these numbers on any target waits.

## Target applications

The targets are public Rails applications, each pinned at a commit:

| Order | Application | License | Commit | Ruby in `app/` | Notes |
| --- | --- | --- | --- | --- | --- |
| 1 | [CodeTriage](https://github.com/codetriage/CodeTriage) | MIT | `b1041cb` | about 3,000 lines | Released Rails 8.1.4.1 and Postgres, 163 Ruby files (app, lib, config, test), 225 locked packages with Bundler, all with checksums |
| 2 | [Lobsters](https://github.com/lobsters/lobsters) | BSD-3-Clause | `264d5897` | about 11,600 lines | Rails 8.1.4.1 and SQLite, 205 Ruby files (app, lib, config, test), 180 locked packages, all with checksums; tests in RSpec |
| 3 | [Writebook](https://github.com/basecamp/writebook) | MIT | `45422f2` | about 4,700 lines | Rails from GitHub at `439aad5` (8.2.0.alpha), SQLite, 227 Ruby files, 132 locked packages, 2 git sources |
| 4 | [Campfire](https://github.com/basecamp/once-campfire) | MIT | `8a58768` | about 6,400 lines | Rails from GitHub at `439aad5`, 385 Ruby files, 144 locked packages, 5 git sources |

A result on any of them can be checked by anyone with the same commit, so progress is reported on them.
A target is added only after the yardstick passes 80% on the ones before it.
The invented shop under `test/fixture/shop` stays as the regression fixture: the smoke run and the existing conformances keep passing on it.
The [daily metrics](../verification/metrics/README.md) measure how far the Lean models reach.

## The order of the work

Each step is chosen by how far it moves the yardstick on the targets, and the next is cut from the numbers of the last.

1. **The yardstick itself:** what the refactoring tool searches, and the refusals by reason.
2. **No false lines:** every line that typing the application's own code adds is read and graded, and each false shape gets a fact that shows the value is there, or stays `untyped`.
3. **The controller's entry points:** `request`, `response`, `session`, `flash`, `cookies`, `headers`, `redirect_to`, `render`, as shipped contracts. A contract's type is withheld where the application calls a public writer of what the reader reads.
4. **Templates:** read as the application's own handlers compile them, first so their calls count as calls, then for the types of what they read.
5. **Parameters,** from callers: private methods and `initialize` first, then public methods whose every call is seen (the same question the refactoring tool asks), then the arguments a library hands on (a job's `perform_later` to `perform`).
6. **The report of roots** for a person, in the order of their effect.

Before 1.0, the right shape wins over compatibility: an output line, a JSON layout, a facts format, a command, or a setting changes when a better one is found, and the change is written in `CHANGELOG.md`.

## Evidence

- Use Lean 4 to specify each rule a contract rests on, independently of the Ruby that writes the types. Prove what acceptance by the executable checker establishes, and check that the evidence extracted from the actual program supplies its premises. A Lean theorem earns its place by proving a law over every input the contract reads; one that restates a definition, or is read by nothing, goes.
- A Lean proof establishes a property of its model under its premises. A conformance establishes behavior for the observed cases. Report both and name the assumptions that connect them.
- Check representative calls and counterexamples in Ruby. Keep the cases that tell valid behavior from an appealing but wrong contract.
- Keep uncertain dispatch, missing sources, native code, and unverified types visible with their reasons.
- A refactoring has, besides the type facts, a behavior obligation for the particular edit: dispatch, evaluation order, effects, and exceptions.

The [verification plan](../verification/PLAN.md) records the current priority. The [experiment notes](../verification/README.md) hold reproduction commands and findings. The [repository skill](../.agents/skills/sigfactory-lean-verification/SKILL.md) gives the procedure for repeating and extending the work.

[Related work](related-work.md) gives the full reference of each work that this design takes an idea from, and says where sigfactory differs.

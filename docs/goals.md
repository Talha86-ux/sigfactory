# Research goals

The goal is to take a large Ruby or Rails application with no type definitions, recover the types of its code and all its locked dependencies, verify the recovered contracts, and use them to refactor safely.
The inputs are the application's source, Ruby and Rails runtime, `Gemfile.lock`, the selected gem archives, and the database schema.
The resulting RBS environment should let a checker run on the application without an external RBS collection.

## The ideal

A person who develops a Rails application adds sigfactory, and the application has RBS that Steep or scarp can check.
This works for any application, on any release of Rails and of its other gems, on the day the release comes out.

For that, sigfactory holds no signature files for gems, and it does not change when a library has a new release.
It holds a small set of axioms and a way to derive the rest from them, on the application's own machine:

- **Axioms.** What Ruby's core and its standard library do, as the signatures that come with RBS itself say, and rules that give the type of a piece of code from its shape: a reader, a delegation, a lookup in a table. Each rule is proved once in Lean, for every code of that shape.
- **Facts.** What the booted application and its locked gems are: the columns, the associations, the routes, the tables that constants hold, and where each method is defined.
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
2. **The application's own gems decide whether a contract applies.** A conformance calls the public API on the gems the application locks, and the result must fit the contract's model. No person reads the new release. Where the behavior differs, the type becomes `untyped`. It never becomes wrong.
3. **Reading the internals is a grade, not a gate.** A conformance shows the behavior for the inputs it tried. A body of an internal method that a person or an agent read against the contract moves the claim toward every input. So does a shape rule, by machine, wherever the code has a shape it knows. A contract with neither still applies when its conformance passes, and its record says which grade it has.
4. **What has no contract stays exact in shape and `untyped` in type.** A gem that no contract names gets its classes, modules, and methods from the booted application, with `untyped` for what is not known. That needs nothing from sigfactory for that gem.

A conformance writes only what it made: a database in memory, tables of its own in a database that the run names, and the output folder. It does not read or write the application's data.

**Where a conformance runs** (decided 2026-12-14). A user's machine runs no conformance by default.
A conformance runs where sigfactory is built, once for each method body that no run has seen, and leaves an observation record: the methods it ran, each with a digest of its body.
The key of a record is those bodies, never a gem version.
On the user's machine sigfactory reads the gems of the application's lock as text and compares.
A contract applies there when every body its record names is the same body in those gems, so the application's own gems still decide (rule 2), by what they hold and not by a run.
Where a body differs, the contract's types become `untyped`, and sigfactory names the methods that changed.
A comparison cannot stand for everything, and the rest is said plainly: a method written in C and a value a database returns are keyed on the Ruby and on the adapter; the application's configuration, schema, and routes are facts read from the booted application; and a new body that fits no shape rule needs one run somewhere before its contract applies again.
sigfactory designs no way to run a conformance on a user's machine until a measurement shows the need for one.

These rules are the direction. [The verification plan](../verification/PLAN.md) says which of them the pipeline holds today; the comparison on a user's machine is not built yet.

### How far from the ideal

Three numbers say how far the work is from the ideal. Report them with the others below.

1. After a library release, the share of an application's types that stay, with no change to sigfactory and no reading. The ideal is all of them.
2. The count of contracts, which is the count of things sigfactory states about a public API. It grows with the features of Rails that applications use, not with releases.
3. For each contract on a lock, its grade: applied on the conformance alone, or also on reviewed bodies, or also on a shape rule.

## Target applications

The targets are public Rails applications, each pinned at a commit when its turn comes. They are taken in this order, from the smallest and most ordinary to the largest:

| Order | Application | License | Commit | Ruby in `app/` | Notes |
| --- | --- | --- | --- | --- | --- |
| 1 | [CodeTriage](https://github.com/codetriage/CodeTriage) | MIT | `b1041cb` | about 3,000 lines | Released Rails 8.1.4.1 and Postgres, 163 Ruby files (app, lib, config, test), 225 locked packages with Bundler, all with checksums |
| 2 | [Writebook](https://github.com/basecamp/writebook) | MIT | `45422f2` | about 4,700 lines | Rails from GitHub at `439aad5` (8.2.0.alpha), SQLite, 227 Ruby files, 132 locked packages, 2 git sources |
| 3 | [Lobsters](https://github.com/lobsters/lobsters) | BSD-3-Clause | `264d5897` | about 11,600 lines | Rails 8.1.4.1 and SQLite, 205 Ruby files (app, lib, config, test), 180 locked packages, all with checksums; tests in RSpec |
| 4 | [Fizzy](https://github.com/basecamp/fizzy) | O'Saasy | not pinned yet | about 16,800 lines | Tried on a local copy only. Its numbers are not published |
| 5 | [Campfire](https://github.com/basecamp/once-campfire) | MIT | `8a58768` | about 6,400 lines | Rails from GitHub at `439aad5`, 385 Ruby files, 144 locked packages, 5 git sources |

CodeTriage comes first because it runs on released Rails and its lock has checksums, so nothing in it waits on an alpha Rails or another trust anchor.
Writebook and Campfire take Rails from GitHub at `439aad5` (8.2.0.alpha) with rack 3.2.9.
Each step runs the same commands as the one before it.
A result on any of them can be checked by anyone with the same commit, so progress is reported on them.
The invented shop under `test/fixture/shop` stays as the regression fixture: the smoke run and the existing conformances keep passing on it.
The [daily metrics](../verification/metrics/README.md) measure each published target from the first one on.

Progress on each application is reported as three numbers:

1. the contracts with evidence, as a count and as a share of the calls the application makes;
2. the calls whose receiver is still `untyped`;
3. the empty cells of a table of the Rails features the application uses against three stages: checked in Ruby, modeled in Lean, and checked in Lean on certificates from the application's own inputs.

Write each result so these can be counted from it: one record per unit, one item per line.

## What success looks like

- Record the source, version, platform, runtime owner, and calling conditions that support each declaration when they matter. Carry unresolved assumptions alongside the declaration.
- Use Lean 4 to specify each supported inference rule independently of the Ruby inference and RBS generator. Prove what acceptance by the executable validator establishes, and check that the evidence extracted from the actual program supplies its premises.
- Check representative calls and counterexamples in Ruby or Rails. Keep the cases that distinguish valid behavior from an appealing but incorrect contract.
- Validate the generated RBS, exercise valid and invalid callers in Steep, and check the same application files before and after a change. When the property spans checkers, keep a runnable Ruby and RBS example that shows the observed difference.

A Lean proof establishes a property of its model under its premises. A runtime conformance establishes behavior for the observed cases and environment. Report both and name the assumptions that connect them.
Key a contract on its premises about the code, not on a library version. Prove each model once for every code that meets its premises, and when a locked library changes, check the premises again by machine instead of reviewing the new version. The conformance on the application's gems decides whether a contract applies, and the premises about internal code give its grade ([the premise sigfactory adds](#the-premise-sigfactory-adds)). Prefer premises derived from the locked code to reviewed bodies, and reviewed bodies to lines that only need to appear somewhere in a file.
Keep uncertain dispatch, missing sources, unsupported native code, and unverified input or result types visible with their reasons. Preserve the application's validation scope and its evidence for possible failures.

## Evidence for refactoring

A recovered signature can establish a type fact about a particular method or call site. Share its provenance, the Ruby and RBS that express the case, the property proved in Lean, and the conditions a validator needs to establish from the actual code. A refactoring also has a Ruby behavior obligation for the particular edit, including any change in dispatch, evaluation order, effects, or exceptions.

## Milestones

1. Make Writebook at its pinned commit a repeatable benchmark, with the shop as the regression fixture. Inventory the entire locked dependency graph and track which packages and API entries have generated declarations.
2. Extend recovery to direct and transitive dependencies, including methods provided by Rails DSLs, mixins, dynamic definitions, and native extensions. Generate signatures from the verified environment and record the gaps that still block callers.
3. Run the same workflow against different application structures. Measure the effect of the recovered signatures on the application's own methods and queries, and keep reproductions of discovered counterexamples.
4. Demonstrate a refactoring on a previously untyped application. Give the checker enough evidence to check the affected call sites and show how it rejects an incompatible change.

For each milestone, report the checked Ruby file set, locked packages and verified archives, public API candidates and observed methods, and emitted declarations. Track argument and return coverage separately. Include unresolved items, `untyped` or weakly constrained slots, and diagnostic changes with their causes. Count generated contracts separately from declarations supplied with a gem or application.

A small proof or a working fixture is an intermediate result. The project reaches its goal when this workflow can build and check an application's full type environment, recover the APIs of its locked dependencies, and support a checked refactoring with evidence a second person or agent can reproduce. Keep Lean in the research and verification workflow so gem users can run sigfactory with its existing runtime dependencies.

The [verification plan](../verification/PLAN.md) records the current priority and its exit test. The [experiment notes](../verification/README.md) hold reproduction commands and findings. The [repository skill](../.agents/skills/sigfactory-lean-verification/SKILL.md) gives the procedure for repeating and extending the work.

[Related work](related-work.md) gives the full reference of each work that this design takes an idea from, and says where sigfactory differs.

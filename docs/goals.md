# Research goals

The goal is to take a large Ruby or Rails application with no type definitions, recover the types of its code and all its locked dependencies, verify the recovered contracts, and use them to refactor safely.
The inputs are the application's source, Ruby and Rails runtime, `Gemfile.lock`, the selected gem archives, and the database schema.
The resulting RBS environment should let a checker run on the application without an external RBS collection.

## Target applications

The targets are two public Rails applications from 37signals under the MIT license, each pinned at a commit:

| Application | Commit | Ruby files (app, lib, config, test) | Locked packages, with Bundler | Gems from git |
| --- | --- | --- | --- | --- |
| [Writebook](https://github.com/basecamp/writebook) | `45422f2` | 227 | 132 | 2 sources (Rails, useragent) |
| [Campfire](https://github.com/basecamp/once-campfire) | `8a58768` | 385 | 144 | 5 sources (Rails, and four more) |

Both take Rails from GitHub at `439aad5` (8.2.0.alpha) with rack 3.2.9.
The first milestone is on Writebook, the smaller one. Campfire follows with the same commands.
A result on either can be checked by anyone with the same commit, so progress is reported on them.
The invented shop under `test/fixture/shop` stays as the regression fixture: the smoke run and the existing replays keep passing on it.

Progress on each application is reported as three numbers:

1. the contracts with evidence, as a count and as a share of the calls the application makes;
2. the calls whose receiver is still `untyped`;
3. the empty cells of a table of the Rails features the application uses against three stages: replayed in Ruby, modeled in Lean, and checked in Lean on certificates from the application's own inputs.

Write each result so these can be counted from it: one record per unit, one item per line.

## What success looks like

- Record the source, version, platform, runtime owner, and calling conditions that support each declaration when they matter. Carry unresolved assumptions alongside the declaration.
- Use Lean 4 to specify each supported inference rule independently of the Ruby inference and RBS generator. Prove what acceptance by the executable validator establishes, and check that the evidence extracted from the actual program supplies its premises.
- Replay representative calls and counterexamples in Ruby or Rails. Keep the cases that distinguish valid behavior from an appealing but incorrect contract.
- Validate the generated RBS, exercise valid and invalid callers in Steep, and check the same application files before and after a change. When the property spans checkers, keep a runnable Ruby and RBS example that shows the observed difference.

A Lean proof establishes a property of its model under its premises. A runtime replay establishes behavior for the observed cases and environment. Report both and name the assumptions that connect them.
Keep uncertain dispatch, missing sources, unsupported native code, and unverified input or result types visible with their reasons. Preserve the application's validation scope and its evidence for possible failures.

## Evidence for refactoring

A recovered signature can establish a type fact about a particular method or call site. Share its provenance, the Ruby and RBS that express the case, the property proved in Lean, and the conditions a validator needs to establish from the actual code. A refactoring also has a Ruby behavior obligation for the particular edit, including any change in dispatch, evaluation order, effects, or exceptions.

## Milestones

1. Make Writebook at its pinned commit a repeatable benchmark, with the shop as the regression fixture. Inventory the entire locked dependency graph and track which packages and API entries have generated declarations.
2. Extend recovery to direct and transitive dependencies, including methods provided by Rails DSLs, mixins, dynamic definitions, and native extensions. Generate signatures from the verified environment and record the gaps that still block callers.
3. Run the same workflow against different application structures. Measure the effect of the recovered signatures on the application's own methods and queries, and keep reproductions of discovered counterexamples.
4. Demonstrate a refactoring on a previously untyped application. Give the checker enough evidence to check the affected call sites and show how it rejects an incompatible change.

For each milestone, report the checked Ruby file set, locked packages and verified archives, public API candidates and observed methods, and emitted declarations. Track argument and return coverage separately. Include unresolved items, `untyped` or weakly constrained slots, and diagnostic changes with their causes. Count generated contracts separately from declarations supplied with a gem or application.

A small proof or a working fixture is an intermediate result. The project reaches its goal when this workflow can build and check an application's full type environment, recover the APIs of its locked dependencies, and support a checked refactoring with evidence a second person or agent can reproduce. Keep Lean in the research and verification workflow so gem users can run railscan with its existing runtime dependencies.

The [verification plan](../verification/PLAN.md) records the current priority and its exit test. The [experiment notes](../verification/README.md) hold reproduction commands and findings. The [repository skill](../.agents/skills/railscan-lean-verification/SKILL.md) gives the procedure for repeating and extending the work.

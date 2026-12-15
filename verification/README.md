# Verification

Lean models, Ruby conformances, and the pipelines that join them. None of it ships in the gem.
See [the research goals](../docs/goals.md), [the current plan](PLAN.md), and [the project skill](../.agents/skills/sigfactory-lean-verification/SKILL.md) for the workflow and a first fixture run.

## Layout

A file goes in the directory of the Ruby or Rails behavior its contract describes, not by the code under study (gem or app) and not by the pipeline that runs it.
A generator, its conformance, its certificate writer, and its test sit together. Every Lean model of these directories sits in `lean/`, and generated certificates import it by its bare module name.
A new contract does not go into an area directory: it gets a folder of its own under [contracts/](contracts/README.md), with its Lean model in it, and the pipeline finds it there. The contracts of the area directories move there one at a time.
`check.sh` fails when a `.rb` or `.lean` file sits directly in `verification/`, and when a file of `readers/` loads a file of another folder.

| Directory | What its contracts describe |
| --- | --- |
| [contracts/](contracts/README.md) | One folder a contract, found by the pipeline: `gems/<gem name>/<contract>/` and `shapes/<rule>/`. [The index](contracts/INDEX.md) lists them from their heads |
| [dependencies/](dependencies) | How locked gem code is fetched, verified, booted, observed, and counted |
| [returns/](returns) | What a method body returns: readers, projections, literals, branches, constructors, delegates |
| [models/](models) | What a model class declares: schema, enums, DSL commands, associations, concerns |
| [queries/](queries) | What a relation or a record call returns: scopes, finders, selections, joins, aggregates, updates |
| [web/](web) | Controllers, actions, parameters, routes, cookies, redirects, responses, broadcasts |
| [signatures/](signatures) | Whether an app's own signatures agree with the booted app, and whether a signature from outside holds on the app's gems |
| [readers/](readers) | Nothing of its own: the readers that contracts, stages, and tests share, each a text or a schema in and plain values out. A reader names no stage, no contract, and no report ([how a contract loads one](contracts/README.md#a-reader)) |
| [application/](application) | The static check of another Rails application and its core analysis |
| [lean/](lean) | The Lean models of the area directories |
| [metrics/](metrics) | The daily counts of the Lean models and of what a target calls and types, and the Rails features they are counted by |
| [targets/](targets) | The target applications, as submodules at their pinned commits: CodeTriage, Lobsters, Writebook, and Campfire. `run.sh` prepares CodeTriage or Lobsters and runs the static portable check on it |

Entry points stay here: `check.sh` checks what a plain checkout can, and `lean_smoke.sh` runs the shop smoke plan.
`check.sh` finds what it runs: every `*_test.rb` and every `.lean` file under `verification/`, several at a time. So a new test or model adds no line to it, and a test that nothing runs cannot exist. It goes on after a failure and names each failed step at the end.
A Lean file imports a file of its own folder by its bare name, and `check.sh` compiles that file first.
`application/portable_check.sh`, which `lean_smoke.sh` and `targets/run.sh` call, runs the conformances, the validation of each contract's signatures, and the certificates several at a time, up to `SIGFACTORY_JOBS` (the processors by default); `SIGFACTORY_JOBS=1` runs them one at a time. The output is the one a run of one at a time writes, with one exception: the seconds in `stages.tsv` of steps that ran at the same time overlap.
The smoke plan ends with [`application/call_verdicts.rb`](application/call_verdicts.rb), which holds calls on the shop to the verdict each should get from the signatures the pipeline wrote: accepted or refused. It writes calls on the shop's models, associations, concerns, and tests into a copy of the checked folder of the pipeline's output, and checks each against those signatures.
A verdict the pipeline does not give yet is a known hole in [`application/call_holes.txt`](application/call_holes.txt), and that list may only shrink: the run fails when a held verdict is lost, when a hole closes and stays on the list, or when the number of holes changes. Remove a hole from the list when a change closes it.

The scripts type check through `Sigfactory::Project.open`, so they use scarp where its gem and binary are installed, as in the cloud environment.
scarp reports what Steep 2.1.0 reports; on the shop smoke plan the two give the same diagnostics.
`SIGFACTORY_CHECKER=steep` runs Steep instead: keep that for a scheduled run that confirms the two still agree.

## Measure a change on the targets

Do not run a target in your own container: one run takes 10 to 40 minutes.
Push your branch and dispatch the Targets workflow on it, with the targets you need:

```sh
gh workflow run targets.yml --ref <branch> -f targets='["lobsters"]'
```

The run keeps its documents under `branches/<branch>/` on the `targets` branch, and its page compares them with the last run of main.
`targets/compare.rb` prints the same comparison from two kept runs ([the targets README](targets/README.md#measure-a-branch)).

## What a contract stands on

A contract ties a Lean model to library code by premises about that code, not by a gem version ([the decision](PLAN.md#current-decision)).
The first premise is the body of each method the contract read: [a marker line in a method whose body is on the reviewed list](dependencies/README.md#reviewed-method-bodies).
A body that nobody read can stand too, at a lower grade: the contract names the conformances that observe it (`OBSERVED_BY`), and in a pipeline [one of them must have run the method with that body](dependencies/README.md#a-conformance-in-place-of-a-reader). The conformance shows the behavior for the inputs it tried; the reading moves the claim toward every input.
"The same body" means the same syntax tree, not the same text.
The body digest walks the def's Prism tree through a frozen table of node types and fields ([`dependencies/tree_digest.rb`](dependencies/tree_digest.rb), form `tree-1`), so whitespace and comments do not count and another Prism version does not move it.
A digest of the tokens was not enough: `return 1` and `return` with `1` on the next line hold the same tokens, but the second returns nil and never reaches the `1`.
Values that a place carries do count: the line of `__LINE__`, and the source's encoding.
A def with syntax the table does not know gets no digest, and its contract stops with that reason; a new table is a new form, and the reviewed list names the form it is in.
In Ruby the same body can still take or return other types, for four reasons. Each has its own check.

| The body is the same, but | The check | Where it is |
| --- | --- | --- |
| another definition answers for the name: a prepended module, the class opened again, a later `def` or `define_method` | In a process that loaded the app's gems, the owner answers the name with the listed def of the listed file, and that def's body is on the list and is the one in the gem's archive. | [`dependencies/active_definitions.rb`](dependencies/README.md#what-a-conformance-stood-on), for every method the markers reach on the app's lock at once |
| a method it calls changed, in the same gem or in another | The conformance runs on the app's locked gems, so it observes the callees the app has. Its closure, each method that ran with its body digest, says whether two locks ran the same code. | [`dependencies/run_evidence.rb`](dependencies/README.md#what-a-conformance-stood-on), for every conformance that loads it |
| a value it reads at run time differs: a table in a constant, an option of the library | The contract names each such value in `RUN_TIME_VALUES` and says how its model holds it: as an argument, under a guard, as an assumption, or free of it. | Each contract, counted by [`metrics/premises.rb`](metrics/README.md#premises) |
| Ruby or a core method differs | The run evidence records the Ruby that ran. A contract that leans on what a core method returns names it in `RUN_TIME_VALUES` as an assumption. | `dependencies/run_evidence.rb`, and each contract |

What stays open: a callee that acts differently only for arguments that no conformance passes.
The closure holds what ran, not what could run.
The gap gets smaller as a conformance draws its arguments from the signature with a property test in place of fixed examples.

The check of the active definition is about the method's owner.
A class between a receiver and the owner that defines the name again is a question of dispatch for the receiver's class; a contract asks it of the app's facts, which hold where Ruby looks for each public method of a patched library class.

## Experiment notes

Each directory keeps the notes of its experiments in its own README.

- [Dependencies](dependencies/README.md): [Measuring the shop dependencies](dependencies/README.md#measuring-the-shop-dependencies), [One reader environment](dependencies/README.md#one-reader-environment), [Checking dependencies without an application boot](dependencies/README.md#checking-dependencies-without-an-application-boot), [Anchoring a lock without checksums](dependencies/README.md#anchoring-a-lock-without-checksums), [Method bodies across Rails versions](dependencies/README.md#method-bodies-across-rails-versions)
- [Method returns](returns/README.md): [Instance readers and overrides](returns/README.md#instance-readers-and-overrides), [Returning an argument](returns/README.md#returning-an-argument), [Stored constructor arguments](returns/README.md#stored-constructor-arguments), [Branch-dependent gem declarations](returns/README.md#branch-dependent-gem-declarations), [Dynamic methods in the shop](returns/README.md#dynamic-methods-in-the-shop), [A guard inside the delegated body](returns/README.md#a-guard-inside-the-delegated-body), [Required arguments with a literal result](returns/README.md#required-arguments-with-a-literal-result), [Returning the receiver](returns/README.md#returning-the-receiver), [Empty method bodies](returns/README.md#empty-method-bodies), [Optional positional arguments](returns/README.md#optional-positional-arguments), [Fixed results with keyword arguments](returns/README.md#fixed-results-with-keyword-arguments), [Stored arguments in dependencies](returns/README.md#stored-arguments-in-dependencies), [Literal returns on several branches](returns/README.md#literal-returns-on-several-branches), [Returning tuple elements](returns/README.md#returning-tuple-elements), [Returning hashes with fixed keys](returns/README.md#returning-hashes-with-fixed-keys), [Returning a local binding](returns/README.md#returning-a-local-binding), [Returning an argument array element](returns/README.md#returning-an-argument-array-element)
- [Models](models/README.md): [Required associations](models/README.md#required-associations), [Record state](models/README.md#record-state), [Model declaration commands](models/README.md#model-declaration-commands), [Table identity and payload types](models/README.md#table-identity-and-payload-types), [Shared model concerns](models/README.md#shared-model-concerns), [GlobalID for records](models/README.md#globalid-for-records), [Models that the booted copy reports](models/README.md#models-that-the-booted-copy-reports), [Results of model reader expressions](contracts/gems/activesupport/reader_expressions/README.md)
- [Queries](queries/README.md): [Query paths and two ways to lose a non-nil value](queries/README.md#query-paths-and-two-ways-to-lose-a-non-nil-value), [Scope receivers and extension methods](queries/README.md#scope-receivers-and-extension-methods), [The two zeros of an ungrouped sum](queries/README.md#the-two-zeros-of-an-ungrouped-sum), [Selected columns on a named scope](queries/README.md#selected-columns-on-a-named-scope), [Joined projections and later association reads](queries/README.md#joined-projections-and-later-association-reads), [Candidate model receivers in the shop](queries/README.md#candidate-model-receivers-in-the-shop), [Active Record transactions](contracts/gems/activerecord/transaction/README.md), [Model queries and association methods](queries/README.md#model-queries-and-association-methods)
- [Controllers and requests](web/README.md): [Parameters in controllers](contracts/gems/actionpack/strong_parameters/README.md), [Named route helpers](web/README.md#named-route-helpers), [Request cookies and cookie jars](web/README.md#request-cookies-and-cookie-jars), [String issuers for signed cookies](web/README.md#string-issuers-for-signed-cookies), [Redirects](contracts/gems/actionpack/redirects/README.md), [Redirect assertions](contracts/gems/actionpack/redirect_assertions/README.md), [Controller response blocks](web/README.md#controller-response-blocks), [Status codes from Rack symbols](web/README.md#status-codes-from-rack-symbols), [Status codes through Rails](web/README.md#status-codes-through-rails), [Devise and Warden helpers](contracts/gems/devise/devise/README.md), [Namespaced controllers and the application object](web/README.md#namespaced-controllers-and-the-application-object)
- Tests: [The test helpers and the test classes the checker declares](contracts/gems/activesupport/assertions/README.md), [Test assertions for matches and collections](contracts/gems/minitest/assertion_calls/README.md), [Action Cable broadcasts](contracts/gems/actioncable/cable_assertions/README.md), [Turbo test helpers](contracts/gems/turbo-rails/turbo_test_helper/README.md), [Integration test contracts](contracts/gems/actionpack/integration/README.md), [Controller test requests](contracts/gems/actionpack/controller_tests/README.md), [Capybara on integration tests](contracts/gems/capybara/capybara/README.md)
- Values: [Integer duration helpers](contracts/gems/activesupport/duration/README.md), [Scalar returns](contracts/gems/activesupport/scalars/README.md), [Readers initialized by parallel assignment](contracts/shapes/objects/README.md)
- [Signatures](signatures/README.md): [Checking positional calls](signatures/README.md#checking-positional-calls), [Candidates](signatures/README.md#candidates), [Two texts that declare the same](signatures/README.md#two-texts-that-declare-the-same)
- [Another Rails application](application/README.md): [Static evaluation on another Rails application](application/README.md#static-evaluation-on-another-rails-application), [The application surface](contracts/gems/railties/application_surface/README.md)
- [Daily metrics](metrics/README.md): [What one line holds](metrics/README.md#what-one-line-holds), [Add a feature or move it forward](metrics/README.md#add-a-feature-or-move-it-forward)

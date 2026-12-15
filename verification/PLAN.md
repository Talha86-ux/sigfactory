# Verification plan

Read [the research goals](../docs/goals.md) for the destination and [the repository skill](../.agents/skills/sigfactory-lean-verification/SKILL.md) for the procedure.

## Current decision

Take the targets in the order of [the research goals](../docs/goals.md#target-applications): CodeTriage at `b1041cb`, then Writebook at `45422f2`, Lobsters, Fizzy, and Campfire at `8a58768`. The current milestone is on CodeTriage; Writebook is paused where [its section](#writebook) ends. Keep the shop smoke run as the regression fixture, and keep every shop conformance passing.

Grow the contracts one method at a time, in the shape of [the status code contract](web/README.md#status-codes-from-rack-symbols): observe the method's outcomes, model the body in `lean/`, certify the emitted RBS against the observation, and run Steep on the same callers with the untyped signature and with the contract. Choose each method from what the current target calls, then check it on the next ones.

Key each contract on premises about the code, never on a gem version (decided 2026-12-14). A Lean proof holds for every code that meets its premises and is written once; when a locked gem changes, the premises are checked again by machine, and a contract whose premise fails goes back to untyped and names that premise. No list of versions lives in the code. A premise is one of four kinds, which [`metrics/premises.rb`](metrics/premises.rb) counts: derived (read from the locked code, named in the contract's `DERIVED_PREMISES`), a reviewed digest (the contract stops when the file differs), a method (a marker line in a method whose body is on the reviewed list, [`metrics/premises.lock.json`](metrics/premises.lock.json)), or a bare marker (a line is somewhere in the file). Derive a premise where you can, keep a digest where you cannot yet and say why, and add no bare marker: `check.sh` fails when the bare marker count rises above [`metrics/premises.ratchet.json`](metrics/premises.ratchet.json), and a change that removes markers lowers the ratchet.

A user's machine runs no conformance by default (decided 2026-12-14, [the goals](../docs/goals.md#the-premise-sigfactory-adds)). A conformance runs in this repository, once for a body that no run has seen, and leaves an observation record keyed on the bodies it ran; the user's machine compares those bodies with the gems of the app's lock, read as text, and a contract whose bodies differ goes back to untyped and names the methods. The pipeline here still runs every conformance on the app's gems: the record and the comparer are not built. What both will read a body with is in the gem: `lib/sigfactory/bodies.rb` gives the digest of each method of a text, and the reviewed list here is keyed by the same digest. [The measurement](metrics/README.md#closures-compared-without-a-run) says what they start from: a closure has about 1,250 methods, a comparison with no gem loaded takes 14 to 28 seconds, and on the neighbour lock of two targets 12 and 10 of 25 closures are the same line for line, so comparing whole closures is too coarse and the record has to name the bodies a contract's type rests on. No way to run a conformance on a user's machine is designed until a measurement shows the need.

The unit of review is one method. A marker line can stay while another line of its method changes, so a contract stops when a marker sits in a method whose body is not on the reviewed list. Write a new marker as `"Owner#name: line"`, which is looked up in that method alone. Each method on the list has a claim, one sentence that says what the contracts take from the method. A changed body is then a bounded question: does the diff touch the claim? [`dependencies/method_review.rb`](dependencies/README.md#reviewed-method-bodies) lists the methods to read for a lock without a run of the app, and records each decision: accept with a note that says why the claim holds, or refuse with the reason. No command puts a changed body on the list unread. The digest covers the method, not what it calls; the conformances on the app's locked gems are the check for callees.

A reviewed body is a grade, not the only way a contract applies (decided 2026-12-14, rule 3 of [the premise sigfactory adds](../docs/goals.md#the-premise-sigfactory-adds)). A contract names the conformances that observe it in `OBSERVED_BY`. In `application/portable_check.sh`, a body that nobody read does not stop such a contract: the lookup writes the method down as a question, and [`dependencies/evidence_check.rb`](dependencies/README.md#a-conformance-in-place-of-a-reader) stops the run only when no named conformance ran the method with that body. A body that was read and refused always stops. What the pipeline holds of the four rules today:

- Rule 1, a contract is about the public API: each conformance calls public methods. The markers still name internal methods, and they now serve as the list of what a conformance must run.
- Rule 2, the app's gems decide: held for the 15 contracts that name their conformances. The other 18 contracts with marker premises stop on an unread body as before, and `premises.rb --check` holds that count as `unobserved`, which may only go down. Not held yet: a marker whose line is gone stops its contract before a conformance runs, because the lookup finds no method to ask about.
- Rule 3, a grade: the summary of `evidence_check.rb` lists each method that stands on a conformance alone. Reading it later (`method_review.rb accept`) moves it to the reviewed grade. No shape rule exists yet.
- Rule 4, exact shape and `untyped` type with no contract: the skeletons do this from the booted app.

On the shop's lock, the named conformances run 166 of the 235 methods that the markers reach, so a new body of one of those needs no reader. `method_review.rb observed` prints the other 69 for each contract: give the contract a conformance that reaches them, or they keep the need for a reader.

The same body can still take or return other types: another definition answers for the name, a callee changed, a value read at run time differs, or Ruby differs. [The verification notes](README.md#what-a-contract-stands-on) give the check for each. A new contract names what its reviewed methods read at run time in `RUN_TIME_VALUES`, and a new conformance is run with `dependencies/run_evidence.rb` loaded, which stops on a listed method that another definition displaced. Prefer a model that takes a table or an option as an argument to one that takes a value for granted, and prefer a rule that holds for any element type (a type variable in the RBS, a variable in the Lean statement) to one rule for each type. The request helpers' keywords (`contracts/gems/actionpack/integration/integration.rb`) and the states `closed?` returns (`contracts/gems/activerecord/transaction/transaction.rb`) are the first derived premises.

A Lean theorem is written for every application before any certificate (the rule since 2026-12-14, [the skill](../.agents/skills/sigfactory-lean-verification/SKILL.md#say-what-a-lean-proof-holds-for)). A user's machine has no Lean, so a certificate for the shop or a target is a test of the pipeline and holds no user's types. The certificate writers were added one a contract, 44 files and 3,141 lines on 2026-12-14, and no table is shared between them yet. The first contract to take the other shape, a checker that Lean proves over a plan that Ruby makes, is `expect` on `params`.

## CodeTriage

The static portable check passes on CodeTriage `b1041cb`, 2026-12-13, with scarp, in 2 minutes, on a copy of the submodule (its lock has checksums) and an archive cache that `dependencies/cache_shop.rb <cache> <copy>/Gemfile.lock` fills. CodeTriage locks Rails 8.1.4.1, the shop's version, so the conformances observe its Rails without its own bundle. The shop cannot boot on CodeTriage's gems (they have no sqlite3), so `SIGFACTORY_TARGET_GEMFILE=<prepared copy>/Gemfile` gives CodeTriage's bundle only to the conformances that load gems and not the shop, such as Nokogiri's. Two changes were needed: its models inherit `ActiveRecord::Base` directly, with no `ApplicationRecord`, and the inventory reads Devise's generator templates (`lib/generators/templates/`) as templates.

| Step | Errors | Calls with an `untyped` receiver |
| --- | --- | --- |
| core | 1785 | 2398 |
| generated | 1949 | 2138 |
| testing | 1536 | 2142 |
| parameters | 1492 | 2075 |
| cookies, formatters, redirects, controller responses | 1486 | 2065 |
| model queries | 1444 | 1996 |
| application surface | 1434 | 1992 |
| integration tests, with Nokogiri from CodeTriage's bundle | 1421 | 1992 |
| Postgres datetime readers, checked on Postgres 16 | 1417 | 1993 |
| fixture accessors on `class ActiveSupport::TestCase`, with String labels and arrays | 1386 | 1843 |
| test classes on the controller, job, mailer and view test cases | 1252 | 1788 |
| every tail-call assertion and its aliases | 1235 | 1788 |
| request helpers of controller tests | 1207 | 1788 |
| skeletons of the app's plain Ruby classes | 1086 | 1589 |
| own defs on models, controllers and test classes | 895 | 1589 |
| test classes written in an app module, such as `GithubFetcher::RepoTest` | 863 | 1589 |
| flash keys and `allow_other_host:` on `redirect_to` | 849 | 1589 |
| `Model.new`, and every writer a model body makes as an untyped key | 838 | 1589 |
| the other methods of the Rails classes and relations the contracts declare, untyped | 582 | 1590 |
| the methods a model's own macros define, untyped where no contract types them | 560 | 1590 |
| skeletons of jobs and mailers on `ActiveJob::Base` and `ActionMailer::Base` | 554 | 1581 |
| a test class written in two files with the same superclass | 530 | 1577 |
| the other Rails classes and modules the app names, untyped, and mailer actions on the class | 502 | 1558 |
| `blank?`, `present?`, `html_safe`, and integer `day`/`days` | 479 | 1550 |
| column writers typed as `Model.new` takes them | 472 | 1550 |
| Capybara's DSL, where the test helper includes it in `ActionDispatch::IntegrationTest` | 398 | 1639 |
| gem constants the app names, with the methods the locked gem answers, untyped | 374 | 1402 |
| jobs and mailers that reach their base through the app's own classes, measured after Capybara and before the gem constants | 379 | 1512 |
| route helpers drawn from CodeTriage's own block, in a booted copy, and on controller tests, measured after the jobs step | 304 | 1375 |
| `order(Arel.sql(...))`, measured before the routes row | 357 | 1387 |
| column writers on models whose `new` stays untyped, from a booted copy that lists the writers above Active Record | 293 | 1375 |
| `where` and `where.not` with a SQL fragment and its binds | 285 | 1381 |
| Devise and Warden helpers from a literal `devise_for`, on controllers and on test classes the signature already declares | 304 | 1499 |
| plain scopes, on the class and on its query, with the body checked as returning the query, measured before the Devise row | 282 | 1376 |
| `belongs_to` with `counter_cache:` and `touch:`, and an untyped overload for each declaration no contract types | 219 | 1370 |
| the model's public class methods on its query, untyped, as a relation runs them scoped to it | 212 | 1370 |
| a Symbol for a string column in a query, and a hash under the model's own table name | 207 | 1368 |
| `any?` without a block and `select` with columns on a `has_many` collection | 198 | 1368 |
| a record's `[]` by attribute name, and the writer of a column whose reader the model replaces | 193 | 1367 |
| an untyped `initialize` on the Rails classes the app names whose own `initialize` is not `Object`'s | 177 | 1367 |
| the rest of `ActionController::Parameters` and the other Rails classes a contract declares, untyped | 170 | 1367 |
| library modules a declared class includes in its body, such as `ActionMailer::TestHelper` | 162 | 1367 |
| a Rails class a contract writes inside a module, such as `ActionDispatch::Request`, takes the methods it leaves out | 154 | 1367 |
| a range or a set for a scalar `where`, and a record, nil, or a set for a `belongs_to` name | 154 | 1367 |
| a symbol destination that is a named route with no required parts | 159 | 1368 |
| helper modules, and the helper an `ActionView::TestCase` includes by its name | 149 | 1367 |
| a def outside any class or module, as a private method of `Object` | 143 | 1367 |
| `name?` of each column as `bool` | 142 | 1367 |
| the reader and writer of a column whose storage is not typed, untyped | 139 | 1367 |
| a plain string naming a column, with an optional direction, in `order` | 138 | 1367 |
| `[]` and `[]=` on the Rails classes a contract declares, untyped | 137 | 1367 |
| a Symbol written to a string column in `new`, `create!`, and its writer | 136 | 1367 |
| a record for an integer column in `where`, as its id | 135 | 1365 |
| the Active Record test modules `rails/test_help` adds to `ActiveSupport::TestCase` | 134 | 1365 |
| implicit namespace modules for directories no file opens | 132 | 1365 |
| `delete_all` on a query of a `has_many :through` association | 129 | 1365 |
| standard libraries the app requires, and a `DateTime` written to a datetime column | 121 | 1351 |
| `from_now`, `beginning_of_day`, `change`, `pluralize`, `delegate`, and comparing a `TimeWithZone` | 112 | 1350 |
| callback blocks such as `before_action do` read as an instance of their class | 107 | 1350 |
| a gem's Minitest integration a test requires, such as `webmock/minitest` | 101 | 1350 |
| a concern one class alone includes reads as that class (Writebook 2323 to 2195) | 101 | 1350 |
| fixture sets whose model is not settled, untyped (Writebook 2195 to 1609) | 101 | 1350 |
| the class that includes such a concern answers its methods (Writebook 1609 to 1254) | 101 | 1350 |
| an integration test answers its session's public methods (Writebook 1254 to 1032) | 101 | 1350 |
| a booted copy's table names and the methods its models answer (Writebook 1032 to 849) | 101 | 1349 |
| namespaced models under an app module, untyped model constants, scope and where-chain gaps, time ranges in where (Writebook 849 to 673) | 101 | 1349 |
| namespaced controllers, API controllers with params and routes, controller macro lambdas on the controller (Writebook 673 to 581) | 100 | 1349 |
| system tests and tests that inherit an app test case, with the route helpers a system test forwards (Writebook 581 to 487) | 100 | 1349 |
| plain classes with `class << self`, and modules that extend themselves (Writebook 487 to 422) | 100 | 1349 |
| app helpers read as the view: ActionView::Base with the routes, every app helper, and the helper_method names (Writebook 422 to 360, CodeTriage 100 to 97) | 97 | 1349 |
| class attributes (mattr_accessor and its kin) on plain classes (Writebook 360 to 338) | 97 | 1349 |
| a concern several declared classes include, read as their union, with its constants and the validates calls in its `included do` (Writebook 338 to 315, warnings 3526 to 3309) | 97 | 1349 |
| update and update! with a key whose column type is unread name the key with an untyped value; a model whose own code updates itself from a hash or a splat keeps them untyped (Writebook 315 to 288) | 97 | 1349 |
| Action Cable: the surface conformance lists its classes where the app locks it, skeletons take its connection and channel bases with their macros, and ActionCable::Connection::TestCase is a test base, also for a test class written inside an app module (Writebook 288 to 276) | 97 | 1349 |
| test classes three or more names deep, such as Oauth::Client::MetadataDocumentTest, where each middle name is a model or a directory module (Writebook 276 to 260) | 97 | 1349 |
| a module some code mixes in where Outline does not see it (a call with a receiver, or one in a block) gets no self from its app includers (Writebook 260, one error moves to the helper TurboStreamActionsHelper, which Turbo's tag builder also prepends) | 97 | 1349 |
| `joins`, `left_joins`, and `left_outer_joins` by a resolved association; a left join's pluck of the other table's id is optional | 97 | 1340 |
| two-column `pluck` as a pair in the asked order, including a repeated column and a nil | 85 | 1359 |
| an enum label string, its symbol, and its stored code read back as the label; nil clears a nullable enum | 94 | 1335 |

A label string, the same label as a symbol, and the stored code are different inputs and the same label on the way out. Nil clears a nullable enum. A symbol that is not a label, and a decimal string in place of an integer code, are refused. The signature is the one already generated for literal enums. On this tree the distinct errors are 94 and the untyped receivers are 1335.

Two columns of `pluck`, including the same column twice, return a pair in the order asked for. A column with no stored value is nil in that pair. Three or more columns stay an untyped row. The conformance checks the order, the opposite order, the repeated column, and a nil time beside a string. The probe accepts the pair and rejects the swapped tuple. On this tree the distinct errors go from 94 to 85 and the untyped receivers are 1359. No diagnostic names `pluck`.

`joins`, `left_joins`, and `left_outer_joins` take an association the contract already resolved, or a string for a join written by hand. `joins` returns the model's query. The two left forms return `_Left`, whose `pluck` of the other table's `id` is optional, because that table can be missing. `distinct` returns the same relation. The conformance deletes the parent: the inner join drops the row, the left join keeps it with a NULL id, a loaded association still answers the parent, and a fresh read does not. On this tree the distinct errors stay 97 and the untyped receivers go from 1349 to 1340.

A scalar column's `where` value also takes a set of that type and a range whose ends are bound as the column, including a nil end. A `belongs_to` name takes the record, nil, or a list or set of records. The result stays the model's query. The conformance, on the shop's Rails and on Writebook's Rails, checks a finite range, an endless range, a set, an empty set, `where(shelf: shelf)`, and that a string range on an integer column is cast. On this tree the distinct errors stay 154 and the untyped receivers stay 1367. The step adds no diagnostic.

On one run of this tree the count before the Devise step is 365 errors and 1499 untyped receivers, and after it 304 and 1499. The step adds no diagnostic and removes 61. A literal `devise_for :users` puts `current_user`, `user_signed_in?`, `authenticate_user!`, and `user_session` on `ActionController::Base`. The conformance sees `current_user` return `User` or nil. The signature leaves that return untyped: `::User?` refuses `present?`, `try`, and the calls that sit behind `authenticate_user!`, and that filter is not a type. `user_signed_in?` is bool. `sign_in` is declared where a test class already includes `Devise::Test::ControllerHelpers` in its body, with a required record and an optional `scope:`. `login_as` is declared where a test class already includes `Warden::Test::Helpers`. A missing record is refused. A class the signature does not already declare is left alone, so the include does not close it. Calls that remain are a `before_action` block whose self is the singleton, `Devise::OmniauthCallbacksController` where self is `Object`, and `ReposHelper`.

On one run of this tree the count before the Capybara step is 475 errors and 1662 untyped receivers, and after it 398 and 1639. The step adds no diagnostic. It types the integration tests' `visit`, `page`, `click_button`, `fill_in`, and the other DSL methods, and it declares the rest of those classes untyped. `select` in those tests was read as `Kernel#select`, so the `Array[IO]` mismatches go away with Capybara's method. `visit` stays untyped: the locked method returns whatever the driver returns.

Moved to the Rails patch before its own (8.1.4.1 to 8.1.4, [a neighbour release](metrics/README.md#a-neighbour-release)), with no contract changed and no body accepted, CodeTriage keeps 94 errors and 1,335 untyped calls: every call stays typed. The two reviewed cookie methods whose body the release changed stand on the cookie conformance that ran them, and nothing stops.
The conformances that boot the shop need the shop moved to the same release, and the route conformance then still boots CodeTriage's copy; without that it drew on the shop and 57 errors came back.

Still unresolved on CodeTriage: typed ids and money (no local codec), and 2 columns of another storage type (`User.email_time_of_day`, a `time`, and `User.favorite_languages`, an array).

28 datetime columns now read as `(::Time | ::ActiveSupport::TimeWithZone | ::Float | nil)`. `blank?` on that union is bool. A guard drops nil and keeps the float, so `last_sent_at < 8.hours.ago` stays refused: the float is not ordered with a time, and `Time#<` does not accept a `TimeWithZone`. `Time.now - last_clicked_at` stays unresolved for the same reason. `Time.zone` stays untyped, because `zone_default` is an open accessor.

Gem constants the application names, such as `VCR`, `GitHubBub`, `Devise`, `Arel`, and `YARD`, are declared from the locked gem with every public method untyped. On the tree after the Capybara step the distinct errors go from 398 to 374 and the untyped receivers from 1639 to 1402. `UnknownConstant` warnings are 83. Mocha's `stubs` and `any_instance`, and Minitest's `stub`, are declared on `Object` and `Class` because those gems add them there. Devise and Warden helper modules are not mixed into the test classes. One new error is honest: `obj.is_constructor?` is called after `respond_to?`, and Steep does not treat that as a guard. The loaded YARD does not define the method.

The route conformance boots the prepared copy of CodeTriage in its test environment, because `devise_for :users` needs its `User` model, and draws the app's block from the static copy in a fresh route set ([notes](web/README.md#named-route-helpers)). It types 33 path helpers; 9 helpers stay untyped as "path segment constraint" (the `*full_name` scope has a pattern, and the 4 university pages fix `id` to one value), and every `_url` form is untyped. The controllers, the integration tests and the controller tests (through `RoutingAssertions#method_missing`) get these helpers, and `User` and 8 other models now keep Active Record's `to_param`, since only `Repo` replaces it. The route helper errors in controllers and tests are gone; 1 new error is a real bug: `UsersController#omniauth_workaround_authenticate_user!` calls `user_path(id: params[:id])`, and `users/edit` and `PATCH users` route there without an `:id`, so a logged-out visitor gets `ActionController::UrlGenerationError` (checked on the booted copy). Still open on routes: the helpers that `Devise::OmniauthCallbacksController` subclasses and view helper modules call.

On one run of this tree the count before symbol destinations is 162 errors and 1368 untyped receivers, and after it 159 and 1368. `url_for` sends a symbol to that name's url helper with no arguments, so the signature accepts only a named route the route conformance typed with no required parts. The two `redirect_to :root` calls in `DocMethodsController` are gone. `redirect_to :root, message:` stays refused: `message` is neither a flash type nor a response option, and the two argument mismatches on that call become one unresolved overload. A symbol of a route that needs a part, and a symbol that names no route, are refused.

The skeletons found two methods that CodeTriage calls and never defines: `EmailRateLimit#frequency` in the error branch of `now?`, and `DocsDoctor::Loader#extension` in `dot_extension`. Each raises NameError when it runs. The redirect contract found a third: `IssueAssignmentsController#click_issue_redirect` passes `message:`, which is neither a flash type nor a response option, so Rails drops the text without a word.

## Writebook

Read and booted on 2026-12-13 from a fresh clone at `45422f2d243e364d9ec69baae28eafca5f330164`:

- `.ruby-version` says 3.4.13; the bundle installs and boots on Ruby 3.4.10 with Bundler 2.5.18, the version the lock names. A copy in the test environment boots with 27 Active Record classes.
- The lock has no `CHECKSUMS` section. `anchor_lock.rb` anchors 118 packages by RubyGems and 14 by git: the 13 Rails gems at `439aad5` and useragent. The inventory reads all 132, with 59523 public candidates, and lists the two jbuilder ERB generator templates apart from parse errors.
- The controllers pass a status Symbol to `head` or `status:` on 41 lines, 6 of them `:unprocessable_entity`.
- The same boot rule holds as for Campfire: a copy of the pinned commit, in the test environment, with its own database.
- Baseline, 2026-12-13, sigfactory `717764f` and scarp 0.1.0, on the 117 files under `app` and `lib`. `scarp stats --format=csv` counts the calls per file:

  | Signatures | Typed calls | Untyped calls | All calls |
  | --- | --- | --- | --- |
  | none (no collection, no `sig/`) | 301 | 1646 | 3308 |
  | `sigfactory init` (collection and `sig/sigfactory/`, 20 models) | 2360 | 888 | 3322 |

  `sigfactory check --no-baseline` reports 34 diagnostics. The two runs count 14 calls apart in all; the cause is not read yet.

- The static portable check passes on Writebook, 2026-12-13: `bash verification/application/portable_check.sh <copy> <cache> <run>/writebook-portable`, on a copy of the submodule with the anchored lock, in about 25 minutes. It reads 202 files under `app`, `lib` and `test` with the generated dependency RBS and no collection. From the schema and the models alone it types 9 models, 37 columns and 4 associations. It leaves 31 models unresolved: 20 for unsupported storage, 4 for explicit model definitions, 4 for unsupported options and 3 with no unique model.

  | Step | Errors | Warnings | Calls with an `untyped` receiver |
  | --- | --- | --- | --- |
  | core (schema and models) | 6729 | 6104 | 4233 |
  | generated dependency RBS | 6884 | 5783 | 4057 |
  | all steps | 5266 | 5504 | 3861 |

  The counts are distinct diagnostics. None of the shop's call contracts (routes, cookies, redirects, controller responses, model queries) accepts a Writebook call yet: each observation of the locked sources stops as unresolved, for example on a different loaded Active Record or a missing local identifier codec. The probes check 41 readers, 13 writes and 9 flow bindings, and every one of the 584 test bodies.

  With scarp (`Sigfactory::Project.open`) the same run takes 2 minutes instead of 25, with the same counts but for three places. Steep stopped with an internal error on 5 places in three helpers and reports them as `Sigfactory::NotChecked`; scarp checks them and reports nothing there. scarp numbers one type variable differently (`T(5)` for `T(14)`). The third place, the writer of `@id_counts[base_id] += 1` in `lib/markdown_renderer.rb:30`, was sigfactory's reading of scarp's document, and now sits at column 18 with either checker.

The shop's call contracts now reach Writebook. Rails 8.2 writes 17 of the source lines the contracts point at differently, with the same behavior (for example `spawn._where!(args.shift, args)` for `spawn.where!(*args)`, and a third argument to `permitted_scalar_filter`); each such marker now names both lines. The conformances boot the shop with Writebook's gems (`SIGFACTORY_CONFORMANCE_GEMFILE=<prepared copy>/Gemfile`), so they observe Rails 8.2 and not the shop's 8.1. Run on 2026-12-13 with scarp, in 2.5 minutes, every Lean certificate checks:

| Step | Errors | Calls with an `untyped` receiver |
| --- | --- | --- |
| before the call contracts | 5255 | 3858 |
| parameters | 5215 | 3759 |
| cookies | 5215 | 3756 |
| formatters | 5221 | 3747 |
| redirects | 5196 | 3747 |
| controller responses | 5184 | 3709 |
| model queries | 5189 | 3661 |
| application surface | 5147 | 3653 |
| routes, in the application surface | 5147 | 3587 |
| integration tests and uniqueness | 4073 | 3579 |
| transactions | 4069 | 3579 |

A step can add errors where it declares a class only in part: once `SecureRandom` is declared with the methods the formatter contract needs, 6 calls to its other methods (`uuid`, `alphanumeric`, `base58`, `random_number`) become `Ruby::NoMethod` instead of untyped. The finders return `Book?`, so 5 test lines that call a method on `Book.last` are refused. Writebook draws its routes with declarations outside the literal subset (`direct` and a path segment constraint), so the route conformance now draws the app's own block, as written, with its gems, and checks the signatures of the 61 observed helpers against the model; 6 helpers (4 `direct`, 2 with a constraint) and every `_url` form stay untyped. Declaring `Rails.application.routes.url_helpers` made `Rails`, the application, and its route set closed types, which refused 41 calls to their other methods (`Rails.root`, `Rails.logger`, `config`); the application conformance now lists every public method they answer, and the surface declares the others untyped, so the routes remove 66 untyped receivers and add no error. Rails 8.2 writes the uniqueness check and `process` differently: `process` takes `query:` and `body:`, which the request helpers now accept where the locked source does. With its sources matched, the integration contract applies to Writebook's 18 integration test classes and removes 1074 errors, most of them calls to `assert_response`, `get`, `post`, and `assert_select` that had no declaration. Three gaps in the contract showed only on real tests and are closed: a model passed to a path helper keeps Active Record's `to_param` (`String?`) when no file of the app replaces `to_param` or `id`; `assert_select` takes its comparisons as keywords (`text:`, `count:`); and `env:` is accepted. Nokogiri and its node set are declared with every public method the locked Nokogiri answers, untyped. One new error is a false one: a route helper refuses a query key it has not seen as a string literal (`new_oauth_authorization_path(client_id: ...)`). Writebook has no polymorphic `belongs_to` (it uses `delegated_type`), so the polymorphic markers, which Rails 8.2 moved into association routes, stay unmatched. Rails 8.2 changes the transaction files whose states `closed?` returns (savepoints, instrumentation, deprecations) and keeps the same states, so both reviewed digests are accepted. Still unresolved on Writebook: cable assertions (the test adapter keys a stream by `String(channel)`, and the cable conformance activates gems from the archive, which does not hold Rails 8.2 from git), and typed ids and money (no local codec). Writebook is paused here; CodeTriage comes first.

## Lobsters

Pinned on 2026-12-14 at `264d5897`, a submodule under `verification/targets/lobsters`:

- `.ruby-version` says 4.0.10. The bundle installs on Ruby 3.4.10 with Bundler 4.0.18 in a copy whose `.ruby-version` and lock say so; the lock names 4.0.20. Rails 8.1.4.1 from RubyGems and SQLite, 180 locked packages, all with checksums, so the static copy is a plain copy of the submodule.
- Its tests are RSpec under `spec/`, which the portable check does not read yet; it checks `app`, `lib`, and `config`.
- Its draw block names a model constant in a constraint (`Category::CATEGORY_FORMAT`), so the route conformance needs the booted copy. The copy runs in the test environment on SQLite, after `bin/rails db:schema:load`, and is passed as `SIGFACTORY_TARGET_GEMFILE`. Without it the route conformance now leaves the routes unresolved with the constant it missed.
- Baseline, 2026-12-14: 1002 errors and 4611 untyped calls with no target bundle; 559 errors and 4172 untyped calls with the booted copy.

| Step | Lobsters errors | Lobsters untyped |
| --- | --- | --- |
| baseline, with the booted copy | 559 | 4172 |
| attribute writes on a job class settle it, and methods the app defines in `class << Rails.application` are typed untyped on the application object | 489 | 4165 |
| Action Mailbox: the base and its macros, and untyped surface methods take a rest of positionals only, so a braceless hash with a Regexp key passes | 461 | 4165 |
| a scope lambda on an association no row types reads the query of the model it names | 458 | 4165 |
| delegate settles a plain class; joins takes the associations the contract did not resolve, several at once, or nested; where takes a joined table's Hash | 456 | 4113 |
| a class may inherit a gem class the gem constant contract declares (parslet, svg-graph, with private and protected methods), and Parslet rules define untyped methods whose block runs on the parser | 355 | 4109 |
| includes takes several, nested, and unresolved associations; exists? takes an id or conditions; count takes a column; pluck takes several columns | 339 | 4091 |
| each column has its dirty predicates (_changed?, _previously_changed?, saved_change_to_?, will_save_change_to_?) with from: and to:, answering a bool | 325 | 4091 |
| a model no other contract declares (a table the schema contract leaves out) is a skeleton under ApplicationRecord, with its validations and callbacks | 320 | 4070 |
| find_by and find_by! take several keys, or an association's, as where does (find_by is where(...).take) | 317 | 4064 |
| where takes a column no type is read for (a float) and a belongs_to the contract did not resolve, with an untyped value | 311 | 4052 |
| where takes a Hash with String keys (a column, or table.column), with untyped values | 308 | 4051 |
| distinct takes any truthy value; pluck takes a column no type is read for, with untyped values (pairs add 3 nil findings) | 309 | 4048 |

## Campfire

Read on 2026-12-13 from a fresh clone at `8a58768`, without a boot:

- `.ruby-version` says 4.0.10. The bundle installs on Ruby 3.4.10 with Bundler 4.0.13, the version the lock names.
- The lock has no `CHECKSUMS` section, and five sources are git revisions: rails `439aad5`, turbo-rails, importmap-rails, propshaft, and surfguard. The inventory and `application/portable_check.sh` refuse a lock without checksums, so Campfire needs another trust anchor: the SHA-256 that RubyGems publishes for each gem, and the commit of each git source.
- The RBS collection needs `ractor-dispatch` 0.3.0 ignored in `rbs_collection.yaml`.
- Campfire's controllers pass a status Symbol to `head` or `status:` on 34 lines. `app/controllers/users/push_subscriptions_controller.rb:15` passes `:unprocessable_entity`, which `Rack::Utils.status_code` takes with a warning. Rails at `439aad5` maps it to `:unprocessable_content` in `ActionDispatch::Response.rack_status_code` first when rack is 3.1 or later, so that call does not warn. A boot of a copy in the test environment returns 422 for it with no warning. The Rails layer admits one more name than the Rack contract.
- The owner agreed on 2026-12-13 that Campfire may be booted to observe it: a copy of the pinned commit, in the test environment, with its own database (`bin/rails db:prepare`). The clone itself stays unchanged. Other real applications stay static input only.

## The RBS collection

The pipeline under `verification/` reads no RBS collection. The released gem still does: `sigfactory init` writes `rbs_collection.yaml`. The goal is that the gem needs none, so the first step was to measure what the collection adds on the same files ([commands and tables](metrics/README.md#with-and-without-the-rbs-collection), 2026-12-14).

- With no collection the typed share of the calls is lower by 3 points on CodeTriage, 9 on Writebook, and 10 on Lobsters.
- The collection declares less than half of that gap: 38 of 100 calls on CodeTriage, 107 of 290 on Writebook, 589 of 1,251 on Lobsters.
- A third to a half of it is what the released gem writes from the booted app and the pipeline does not write yet: a model's `find` and `select` with the model's own type, association readers, route helpers, and the app's own classes that no skeleton declares. The gem keeps writing those when the collection goes, so they are no loss to it. They name the collection's types today, such as the relation classes, and must stand on the generated dependency signatures instead.
- RBS's own standard library gives 5 of those calls on CodeTriage, 72 on Writebook, and 26 on Lobsters, mostly `URI`, then `JSON` and `Digest`. They ship with rbs, not with the collection, but the collection's lock is what names them for an app today (35 libraries in Writebook's lock). The pipeline names none, so those constants are untyped there.
- The collection's own part hangs on few declarations. On the three targets together: `flash` (143 calls), `errors` of a model (76), Nokogiri's two constants (74), `tag` (32), `mail` of a mailbox (31), `find_each`'s block (25), `first` on a relation (22), `Rails.env` (18), `Rails.cache` (18), `response` (14). Rails' own gems carry about four fifths of it; the rest is Nokogiri, ruby-vips, YARD, and a few more gems with a folder in the collection.

So the order of work:

1. Close the part that needs no collection: name the standard libraries the booted app loaded, and put the gem's signatures of the app on top of the generated dependency signatures.
2. Treat a collection signature as a candidate, never as a premise: take one declaration from the list above, check it on the app's gems with a conformance as any other contract, and write it into the generated signatures when it holds. The list ranks the candidates by the calls each one opens.
3. Then the gem writes the dependency signatures itself and `init` stops writing `rbs_collection.yaml`.

Done of step 1 (2026-12-14): the pipeline's last stage, `with_standard_libraries`, names the standard libraries the frameworks loaded ([how](application/README.md#static-evaluation-on-another-rails-application)). The standard library rows left the gap on all three targets: the calls only the collection's side checks went from 100, 290, and 1,251 to 95, 215, and 1,194. The released gem does not do this yet, and the gem's signatures of the app still stand on the collection.
The stage also adds, untyped, each method a loaded class of those libraries answers that no signature declares, so a method a gem added to such a class is not refused: the two wrong errors of the first run are gone (Writebook 259 errors at this stage, Lobsters 308, CodeTriage 94).

### A candidate signature

Step 2 has a design and a first version ([commands](signatures/README.md#candidates)).

A candidate is one method type that sigfactory did not make: a line of an RBS collection, of the signature files a gem ships, or of a file a person wrote.
A run names the files in `SIGFACTORY_CANDIDATES`. They are read when the signatures are generated and are never committed here. The record of a run holds the digest of each file.
The owner decided on 2026-12-14 where candidates come from in the released gem: it reads none by default, and an RBS collection an app has installed is one optional source of them.

A candidate reaches the signatures only through a check on the app's gems, and each one leaves a record:

- `observed`: a conformance called the method on receivers it made itself, and every result was a value of the candidate's type. The method is public and its parameters, as Ruby gives them, are the candidate's.
- `dropped`, with the reason. `contradicted`: a call returned another value; that includes nil for a candidate that does not say nil. `shape`: the method is not public, or takes other parameters. `unreached`: the gems do not answer the method, or the conformance could not make a receiver or a call. `unsupported`: the check does not know this form of type yet.

A dropped candidate changes nothing: the method stays `untyped`. A candidate is never made wider to fit what the conformance saw, because the wider type would be sigfactory's guess.
A third record, `derived`, is for a candidate that a shape rule gives from the method's body. It is the stronger grade, as for a contract, and it is not built yet.

An observed type has the grade of a contract that stands on its conformance alone (rule 3 of [the goals](../docs/goals.md#the-premise-sigfactory-adds)), with no Lean model behind it. It speaks for the calls the conformance made, and the record says so:

- The conformance loads the frameworks and not the app. A definition a gem or the app puts in front of the method at boot is not seen. The released gem checks inside the booted app, where this limit goes away.
- The receivers are new and empty. `response` of a controller is nil outside a request, so the candidate that says a response is dropped as contradicted. A receiver in the state the app's code meets it in, such as a controller inside an action, is the next piece of work, and it is what opens `flash`, `response`, and `request`.

The first version knows one form: an instance method with no parameters that returns an instance of one class, or that or nil. The type is written with an untyped block, since Ruby runs any method with one.
The conformance names the classes that answer with the method's own definition. The signature takes the type on each of those it declares, in place of the untyped declaration from the surface. A method a contract already types keeps the contract's type. A class below that answers with another definition is declared `untyped` for that method. The return class is declared from what the loaded class answers, untyped in every method, where nothing declares it.
The candidates come after every other stage, as `with_candidates`, so the stages before are the same with and without them.

First run (2026-12-14), with a file kept outside this repository that holds three candidates: `errors` of `ActiveModel::Validations`, and `response` and `request` of `ActionController::Metal`.
On each of the three targets `errors` is `observed`, 4 calls of 4 gave an `ActiveModel::Errors`, and it is written on `ActiveRecord::Base`. The body the conformance ran has the same digest on all three, Writebook's Rails from git included.
`response` and `request` are `contradicted` on each: nil on a controller outside a request.
The untyped calls of the last stage go from 1,330 to 1,327 on CodeTriage, from 3,989 to 3,922 on Lobsters, and from 2,726 to 2,723 on Writebook. No error comes or goes, and the stages before are 94, 309, and 256 errors as they were.

Next, in the order of the calls each opens: receivers in the state the app meets them in (a controller in an action, a view, a relation of a model, a mailbox with a mail), class methods that need the booted app (`Rails.env`, `Rails.cache`), methods with parameters, and the `derived` record.

Measure again with the same commands after each step. The gap should fall, and the errors only one side reports are the cases to read: they are where one of the two sets of signatures is wrong about the app.

### The released gem with no collection

Step 3 starts from what the released gem does today when the app has no `rbs_collection.yaml`.
The gem already has most of a floor for it: with no collection, Reflect describes each class and module outside the app's code that the app leans on, and the gem writes them as untyped skeletons, exact in shape (rule 4 of [the goals](../docs/goals.md#the-premise-sigfactory-adds)). `sigfactory init` already puts a `library` line in the Steepfile for each standard library those classes come from.

A trial on 2026-12-14, on the copies of the three targets that `types.sh` makes, with the collection, its lock, and its folder removed and `sigfactory init` run again:

| Target | Typed with the collection | Typed with none | Diagnostics that come | Diagnostics that go |
| --- | --- | --- | --- | --- |
| CodeTriage | 1,268 of 2,114 (60.0%) | 1,174 (55.5%) | 42 | 51 |
| Writebook | 2,353 of 3,322 (70.8%) | 1,991 (59.9%) | 157 | 12 |
| Lobsters | 6,524 of 9,892 (66.0%) | 5,404 (54.6%) | 165 | 85 |

The trial needed four changes, and they are the work of this step:

1. **Reflect read every constant it met.** A constant that holds an object that answers neither `is_a?` nor `name` stopped the read. Fixed first.
2. **The gem's signatures name what the collection declares.** A model's signature extends `ActiveRecord::Base::ClassMethods` and its relation classes include `ActiveRecord::Relation::Methods`. Both are generic modules that only the collection has. It also names `ActiveRecord::Relation`, `ActiveRecord::Associations::CollectionProxy`, the alias `Arel::Nodes::t`, and a generic `ActiveSupport::HashWithIndifferentAccess`. With no collection the gem asks the booted app for the real classes among them, as it does for any class outside the app, and writes neither the two generic modules nor the alias.
3. **What a gem adds to a core class.** Most of the diagnostics that come are a method that Active Support adds to `Integer`, `String`, `Time`, `Object`, `Module`, or `Enumerable`: `hours`, `present?`, `Time.current`, `delegate`, `index_by`. RBS's core signatures close those classes, and the collection is what declared the additions. The booted app knows each addition and its parameters, so the gem declares them untyped, as the pipeline does for the standard libraries.
4. **A block that Rails runs on an instance.** `before_action`, `rate_limit`, and a validation's `if:` run their block on a controller or a record. The collection says so with a self type, and an untyped skeleton cannot. Each such macro is a statement about the public API, so it is a contract's to make.

The diagnostics that go are wrong ones the collection causes: its closed Rails classes do not know what a gem adds at boot, such as Devise's `current_user` on a controller. The skeletons from the booted app do.

The calls that only the collection's side checks at the floor are 105 on CodeTriage, 220 on Writebook, and 945 on Lobsters (`call_gap.rb`, as above). By the declaration where the floor lost the receiver's type, `params` is first on all three (50, 97, and 227 calls). Then come `flash` (7, 0, 135), `request` (7, 16, 36), `errors` of a model (0, 3, 74), `tag` (31 on Writebook), `Rails.application`, `Rails.env`, and `Rails.cache` (8, 21, 60), Nokogiri's two constructors (62 on Lobsters), and the block parameter of `find_each` and `each` on a relation (39 on Lobsters). Few of them are a model's own type: the columns, the associations, and the query methods the gem types itself stay typed.

The owner decided on 2026-12-14: once the diagnostics that come are gone, `sigfactory init` stops writing `rbs_collection.yaml`. The typed share falls by 5 to 11 points on that day, and contracts and candidates bring it back afterward. An app that has a collection and a Steepfile that reads it keeps both; sigfactory no longer asks for one.

Done on 2026-12-14: `sigfactory init` writes no `rbs_collection.yaml` and installs none, and `types.sh` and the daily metric measure an app with none. By then the gem at the floor types 1,216 of 2,114 calls on CodeTriage (57.5%), 2,140 of 3,322 on Writebook (64.4%), and 5,607 of 9,892 on Lobsters (56.7%), so the drop on the day is 2.5, 6.4, and 9.3 points. `sigfactory check` reports 67, 35, and 325 diagnostics with none and 119, 37, and 406 with the collection. The diagnostics that still come only with none were read one by one: a receiver that may be nil where the collection's side lost the type, and an empty literal handed to a method of an untyped `params`, which goes when `params` is typed. The shop fixture keeps its collection, as the app that has one, and `test/no_collection_test.rb` checks a copy with none with both checkers.

What this step does not do: it moves no contract of the pipeline into the gem. The gem at the floor writes what the booted app shows, and that needs no proof on a user's machine and no conformance, so a first run stays a matter of seconds. Moving a contract into the gem comes after, one public API at a time, `params` first. The plan for it is that Lean checks, in this repository's CI, that the Ruby code which accepts a contract's plan accepts only sound ones; a user's machine runs that Ruby code and compares method bodies with the contract's observation record, and runs neither Lean nor a conformance (see [Current decision](#current-decision)).

## Last run

Ruby 3.4.10, Lean 4.36.0, rbs 4.2.0, Steep 2.1.0, the shop lockfile with its 66 checksummed archives and the Bundler 4.0.18 archive.

The handoff reproduced:

- `bash verification/lean_smoke.sh <cache> <run>/smoke` emitted 33 dependency declarations, rejected 8, and left 780 uninferred. Steep checked 36 positive cases and rejected 74 negative cases.
- The generated `Certificates.lean` checked on its own. A copy with a changed `runtime.json` stopped at `Stale runtime`. A copy whose RBS moved the projected slot, with its digest updated, failed `decide` in Lean.
- `bash verification/check.sh` and the verification tests pass.

The first new contract, `Rack::Utils.status_code`, passes with `bash verification/web/status_code_check.sh <cache> <run>/status_code`:

- The claim is `(::_ToI | <the 60 table names>) -> ::Integer`. `:nope` breaks the wider `(Symbol) -> Integer`: it raises `ArgumentError`.
- Lean proves that every admitted argument returns an Integer without a warning, that the RBS literals equal the table keys, that the model predicts all 72 observed calls, and that `:nope` and `:not_a_status` raise. The theorems use no `sorry` and no axiom beyond `propext` and `Quot.sound`.
- On the same two probe files, the untyped signature gives 0 errors and 7 unchecked calls. The contract gives 5 errors, one on each negative line, and 0 unchecked calls.
- The remaining premises: `to_i` returns an Integer, `is_a?` and `Symbol#to_i` are not redefined, and the table does not change after load. The `module_function` instance method and the Rails callers through Action Dispatch are not covered.

See [the shop checks for required associations](models/README.md#required-associations). A required `belongs_to` reader is nilable: `Order#customer` is `() -> ::Customer?`. The booted shop returns nil for an order whose customer row is gone, for a scope that hides the customer, and for an assignment of nil that has not been saved. `optional:` still says whether the foreign key may be null. The conformance accepts a customer and nil, and rejects an order. Run on 2026-12-14 with Ruby 3.4.8, scarp 0.1.0, and the shop lock.

## Next exit test

The first milestone was on Writebook, before CodeTriage moved to the front:

1. Done: the inventory reads all 132 anchored packages. The two ERB templates in jbuilder's generators are listed as `generator_templates`, not as parse errors.
2. Done: the static portable check passes on Writebook ([numbers](#writebook)), and the call contracts for parameters, cookies, redirects, controller responses and model queries now apply to Writebook's calls on its own Rails. The route helpers, the uniqueness validation, and the integration tests followed. Next, transactions and cable assertions.
3. Done on Writebook: [the Rails layer contract of a status Symbol](web/README.md#status-codes-through-rails) for `rack_status_code` and `head`. Writebook's 27 `head` calls pass and its own diagnostics do not change. Run the same check on Campfire. The `status:` option of `render` stays unchecked, because the collection types `render`'s options as `untyped`.
4. Done: `Order#customer` is `() -> ::Customer?`. A required `belongs_to` reader returns the record or nil.

Keep absent, rejected, or unsupported entries visible, and update this plan when a new rule has an exit test. Put detailed results in [the experiment notes](README.md).

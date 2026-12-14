# Another Rails application

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Static evaluation on another Rails application

Run from this repository with a trusted application checkout, a directory
of pinned gem archives and a new output directory.

```sh
bash verification/application/portable_check.sh /path/to/app /path/to/cache tmp/static
```

The lock must have checksums and the cache must select one variant per
resolved gem. The initial inventory fails on unavailable packages or
unparseable library sources. As in the shop experiment, the library
inventory counts candidates, not confirmed public runtime APIs. It does
not add those candidates to the static checker. Keep reports local since
they contain paths, method names, code locations and diagnostics.

[The static adapter](portable.rb) reads Ruby files under app, test and
lib, a literal db/schema.rb and Gemfile.lock. It does not boot the app,
load its Gemfile, read its RBS or Steepfile, or use the shop templates.
It checks the identical Ruby file list at each stage. It records both raw
diagnostics and distinct entries after comparing path, line, column,
severity, diagnostic code and message. A failed overload may report
the same nested error repeatedly. Use distinct counts for comparisons.

The run keeps the folder the checker read at the last stage in
`checked/` of the output directory: the Steepfile, the signatures, and
each Ruby file as the checker read it. Run the checker there again to
get its calls, such as for
[a comparison with another set of signatures](../metrics/README.md#with-and-without-the-rbs-collection).
Keep it local too.

The conformances boot the shop with the shop's own gems. When the target locks
other versions, set `SIGFACTORY_CONFORMANCE_GEMFILE` to the Gemfile of a copy of
the target whose bundle is installed, and the conformances load those gems
instead, so they observe the versions the target locks.

```sh
SIGFACTORY_CONFORMANCE_GEMFILE=/path/to/prepared-copy/Gemfile bash verification/application/portable_check.sh /path/to/app /path/to/cache tmp/static
```

When the shop cannot boot on the target's gems, such as a target without
sqlite3, set `SIGFACTORY_TARGET_GEMFILE` instead. Only the conformances that load
gems and not the shop, such as Nokogiri's, then use the target's bundle.

A source marker is one line, or a list of the lines that different versions
write for the same behavior. Add a version's line to the list only after
reading that the behavior around it is the same.

Pass an isolated archive-check output as a fourth argument to typecheck
the same files with both generated environments.

```sh
bash verification/application/portable_check.sh /path/to/app /path/to/cache tmp/combined tmp/archive-checked
```

The linkage checks the application lock, archive identities and conformance
digests before it imports dependency declarations. Identical method
declarations are included once. A conflicting declaration stops the
linkage with its owner and method name. The run emits `combined.rbs`,
validates it without an RBS collection, and records `with_dependencies`
alongside the application-only diagnostics. Newly checkable calls can
also point to an observed method with no emitted signature. The report
keeps those diagnostics and records the observed source location.
Bundles with constructor observations also import their generated generic
constructors and readers after reproducing both the RBS and its evidence
from the verified conformance. Older bundles without constructor observations
remain usable. The composition report counts attribute readers and checks
that reopened classes agree on their type parameters.

The application surface uses the conventional `config/environment.rb`
bootstrap to type `Rails.application` in application code. The conformance
observes `nil` before registration and the configured application after
boot. Verified path helpers are attached to the application's own route
set. A direct `include Rails.application.routes.url_helpers` on a top-level
class can also receive instance signatures. The conformance compares calls on
the helper module and an instance that includes it. The projection checks
the source location and skips visible local overrides and competing mixins.
A constructor with one required argument and a sole direct assignment of
that argument receives its exact call shape. The argument accepts any value
at construction time. Whether the value is suitable for a later route call
remains a separate condition.
A custom configuration reader is emitted for a used, unique literal
assignment when the checked configuration class has no method with
that name. An already declared class can also receive signatures for
singleton methods that directly return a known config reader or pass one
positional argument unchanged to a known route helper.

[Schema readers](../models/portable_schema.rb) require a conventional top-level
ApplicationRecord hierarchy, matching snake-case stems with a simple
plural s, and visible keys for direct associations. They rely on ordinary
Rails dispatch, no later redefinitions and standard column codecs.
Explicit attribute overrides and unsupported storage stay unresolved.
Even a required column can be nil on an unsaved record. A collection
interface only models the listed overloads. Missing calls can be coverage
gaps. Conditional readers are not certified facts about a running app.

[Test contracts](../testing/portable_tests.rb) inspect locked Minitest and Rails
sources and direct subclasses. Every `assert_*` and `refute_*` method
whose body ends in `true` or in a tail call to another such method counts,
and so does a plain alias of one, such as `assert_not_nil` for
`refute_nil`. The collection assertions keep their own signatures.
The top type on assertion inputs permits
arbitrary observed values, without supplying a type for their own calls.
The return true describes normal completion only. [AssertionPath](../lean/AssertionPath.lean)
proves propagation through finite tail-call chains, assuming no early
normal return. [Certificates](portable_certificates.rb) compare these
results with the emitted assertion types. Guard selection, test loading,
method lookup and syntax extraction remain assumptions. The test adapter
requires minitest, activesupport and actionpack.
Direct subclasses of `ActionController::TestCase`, `ActiveJob::TestCase`,
`ActionMailer::TestCase` and `ActionView::TestCase` count too, once the
locked archive shows that base descending from `ActiveSupport::TestCase`.
They get its assertions and test blocks, and none of the helpers each base
adds.
A top-level class written in one of the app's own modules, such as
`class GithubFetcher::RepoTest`, counts too, and that module is declared
with it. A class written in several test files counts once, when every
file names the same superclass.

[Skeletons](portable_skeletons.rb) declare the app's own plain Ruby
classes under `app/` and `lib/` that no other contract declares, with the
methods [Outline](../../lib/sigfactory/outline.rb) reads from their source
and untyped values. A class is declared only when every body of it holds
defs, constants, nested classes, and the macros Outline reads, and when
its superclass and mixins are such classes and modules or Ruby's own. A
module with instance methods stays out, because its methods run on a
class the source does not name. A class may also inherit `ActiveJob::Base`
or `ActionMailer::Base`, directly or through the app's own classes, when
its body calls only that base's macros that define no method (`queue_as`,
`retry_on`, `default`, `layout`, callbacks) and its blocks hold no def. [Skeleton](../lean/Skeleton.lean) proves
that the RBS slots accept the same positional counts as the Ruby
parameters, and [the certificates](skeleton_certificates.rb) carry each
method's counts from both sides into that theorem.
The same step adds the defs that the source under `app/`, `lib/` and
`test/` writes on a class another contract declares, such as a model's own
methods or a test class's helpers, where no declaration of that class or
of anything nested in its name already names the method. A generic class
is left as it is.

The contracts declare some Rails classes (`ActiveRecord::Base`, `ActionController::Parameters`,
`ActionController::Base`, the test cases) and each model's relation and
association proxy (`_Query`, `_Rows`) with only the methods they type, so
every other method would be refused. [The surface conformance](library_surface_conformance.rb)
loads the locked Rails frameworks, without the app, and lists the public
and private instance methods and the public class methods of each, and
[the surface](portable_library_surface.rb) declares, untyped, each one
that the class, its superclasses and the modules they mix in do not
already declare. An interface takes them in its one declaration. A
method a gem or the app adds at boot is not listed and stays refused.
A model's declaration also takes, untyped, each method a macro in its own
body defines (association readers, writers and builders, `attr_*`,
`has_secure_password`) that no contract types, such as the reader of a
`belongs_to` with options the association contract does not read.
The conformance also lists each other class and module of those frameworks that
the app's sources name, such as `ActionMailer::TestCase`,
`ActiveJob::TestHelper` or `ActionView::Helpers::DateHelper`, with every
method it answers. One no contract declares is declared with them all,
untyped, under its superclass where that is declared, or else under the
nearest superclass Ruby defines that takes no type arguments. A nested
name is declared only inside names that are declared or listed, since an
outer name may be a class. This runs before the skeletons, so an app class
may mix in such a module. A mailer's skeleton also answers each public
action on the class, as `ActionMailer::Base` does.
A class whose own `initialize` is not `Object`'s, as the conformance says, also
takes an untyped `initialize`, so `new` passes it any arguments; a model's
typed `initialize` still comes first.
A class another contract declares also takes each library module its body
includes, such as `ActionMailer::TestHelper` in a job test, where the
signature declares the module and no nesting could name another.
A class a contract writes inside a module, such as `class Request` in
`module ::ActionDispatch`, is found by its full name, so it takes the
methods it leaves out too.
The index operators `[]` and `[]=` a class answers, such as
`ActionController::Parameters#[]=`, are added the same way.
Where a test file requires `rails/test_help`, the conformance first includes
the Active Record test modules that file adds to `ActiveSupport::TestCase`
(`TestFixtures`, `TestDatabases`, and the query assertions), so
`fixtures` and the rest are listed.
A directory under an autoload root that no file opens, such as
`app/controllers/users/`, is a module the autoloader makes. It is
declared where Ruby does not define the name and a class inside it is
written, and test classes may be declared in it. A core superclass with
type parameters, such as `KeyError`, is not taken as a skeleton's parent.
A helper module under `app/helpers/` is declared with its methods even
though they are instance methods: Rails mixes it only into views and into
the `ActionView::TestCase` its name gives, so it hides no typed method.
Such a test class includes that helper, found as Active Support finds it,
unless its body names another with `tests` or `helper_class=`.
A def written outside any class or module, such as a helper at the end of
`test/test_helper.rb`, is declared as a private method of `Object`, unless
Ruby itself already answers that name.
A column whose storage the schema step does not type, such as a Postgres
array or a `time` column, still has Active Record's reader and writer;
those are declared untyped on the model.

A Rails app names `URI`, `JSON`, or `Digest` with no `require` of its own,
because the frameworks loaded them. The rbs gem ships signatures of the
standard library, and nothing names them for the checker when no RBS
collection is read. So the surface conformance also lists the require name of
each file loaded once the frameworks are required, before it requires
the test cases or anything of its own. The last stage,
`with_standard_libraries`, adds a `library` line for each of those names
that the rbs gem has a folder for (`net-http` for `net/http`), on the
signatures of `with_application`, and `checked/` keeps that stage. It
holds three assumptions, which the report lists under
`standard_libraries`: the app boots every framework its lock holds; a
signature is the rbs gem's, for the Ruby it came with, and a newer copy of
a default gem in the lock is not compared with it; and a class of a
library is the one the frameworks loaded, so what the app's other gems
add to it at boot is not listed and stays refused.

The rbs gem's declaration of a library class is closed, and a gem adds
methods to such classes: Active Support adds `html_escape_once` to
`ERB::Util`, and `BigDecimal` answers the `minutes` it adds to `Numeric`.
So [the generator](portable_standard_libraries.rb) writes a plan of every
class and module the rbs gem declares for a library, the surface conformance
lists what each loaded one answers, and the stage adds each method that
no signature declares, untyped (`standard_library_surface` in the report,
`standard_libraries.rbs` in the output). It types nothing. A class of
Ruby's core that a library's signature reopens, such as `Array` for json,
is left out: what a gem adds to a core class belongs to the contracts on
core extensions. A method that the library's signature declares and
another gem defines again keeps the signature's type, since RBS takes no
second declaration; the report names each one under `displaced`. With
Rails 8.1 those are `+`, `-`, `to_time`, and `xmlschema` of `Date`, the
first three of `DateTime`, `h` and `html_escape` of `ERB::Util`, and
`to_json` of `OpenSSL::Buffering`.
On 2026-12-14 each of the three targets got the same 35 libraries. The
errors and the untyped calls of the stage before and of this one:
CodeTriage 94 and 1,335, then 94 and 1,330; Lobsters 309 and 4,048, then
309 and 3,989; Writebook 256 and 2,841, then 260 and 2,726. A receiver
that gets a type shows new errors and removes others. Writebook loses 12
(`SecureRandom.uuid`, `to_json`) and gets 16: `request_uri` on the union
that `URI.parse` returns (5), `origin` on a `URI::Generic` (2), a `String?`
such as `URI#host` used as a String (8), and the one `html_escape_once`.
Lobsters loses 4 and gets 4, one of them `BigDecimal#minutes`, which the
duration contract does not declare on `Numeric`. Those counts are from
before the stage added what the loaded classes answer. With that, about
1,590 untyped methods on 257 classes and modules, the one
`html_escape_once` and the one `BigDecimal#minutes` are gone and nothing
else moves: Writebook has 259 errors at this stage and Lobsters 308.

A run that names signatures sigfactory did not make in
`SIGFACTORY_CANDIDATES` gets one more stage after that one,
`with_candidates`: each method type in those files that a conformance saw hold
on the target's gems, on the same signatures and libraries
([how](../signatures/README.md#candidates)). `checked/` then keeps that
stage. No stage before it reads the candidates, so their counts are the
same with and without them.

[Coverage probes](portable_probes.rb) introduce a deliberate error inside
each supported test block in temporary copies and check every reader with
both the original spelling and a typo. Passing probes establish that
Steep checked those calls. They do not establish the runtime truth of
each reader type. The static shop baseline includes all 36 Ruby files.

| Static shop stage | Distinct errors | Distinct warnings | Distinct untyped calls |
| --- | ---: | ---: | ---: |
| Core | 98 | 240 | 118 |
| Schema | 106 | 214 | 110 |
| Schema and tests | 103 | 209 | 109 |
| Finders and setup | 103 | 208 | 108 |
| Updates and association predicates | 101 | 208 | 108 |

The last stage checks 19 reader names and two test bodies. Exposing an
incomplete model interface can increase the number of missing methods.
Compare these stages separately from the booted shop benchmark.

### Finder returns and setup state

[The flow adapter](portable_flow.rb) emits a separate `flow.rbs` containing
the previous stages plus single-column find_by and find_by! overloads
on classes and collection interfaces. String columns can retain their
type through simple strip and case conversions under standard String
dispatch. [Direct returns](portable_returns.rb) recognize association
lookups by a column of matching type and block filters with no explicit
break or return. The result describes successful execution. It does not
guarantee that a row is present or that a predicate can never fail.

With a direct fixtures :all on `ActiveSupport::TestCase` in the
conventional test helper, nested in `module ActiveSupport` or not, the adapter
reads literal top-level fixture labels as YAML syntax. It never evaluates
ERB. It assumes inline ERB values do not change the document structure.
A call with one label, a known Symbol or a String, returns the record;
a call with none or with two or more returns an array of records, as
`Finder.access` in Lean proves. A label the set lacks raises. In a single setup block, direct stores
can feed subsequent collection lookups. Conditional stores and repeated
writes do not establish a binding. The test-class declarations assume
successful setup, no reads before it, and no indirect changes. Controller
callback ordering is outside this rule.

[Finder](../lean/Finder.lean) separates a nil result from a missing row that
raises and proves that filtering cannot add an element. [The checker](../queries/finder_certificates.rb)
reparses both finder overload sets and confirms the owner, required
keyword names and nilability decisions. Ruby supplies dispatch and column
evidence. The controlled [Rails conformance](../queries/finder_conformance.rb) in shop_check
checks a missing row and a matching row on both receivers, normalization,
reload identity and collection filters. The portable run itself stays
static and checks each setup binding and each model's finder distinction
with positive and negative Steep probes.

### Transaction status and model commands

[Update](../lean/Update.lean) models six paths for one save without an enclosing
transaction. It proves the exact set of normal return values for these
paths and identifies when a true status can coincide with a rollback.
The model distinguishes a callback throwing :abort from a callback
raising ActiveRecord::Rollback. It assumes the usual Active Record
transaction wrapper and no application replacement of the write method.

The [shop conformance](../queries/update_conformance.rb) receives 24 cases from Lean through
projections.sh. On each path it checks the result or exception and
reloads a stored marker to detect whether the save persisted. It also
compares observed values with every generated overload in the shop
record interface. A rollback during the update can return nil. Rolling
back at before_commit can return true while leaving the old row in place.
A rollback raised after the commit cannot undo the write.

[The static adapter](../queries/portable_updates.rb) collects nonempty sets of
keyword names used at update sites. It intersects each set with the
model's supported columns and standard writer domains. It assumes
ordinary Rails coercions and emits a subset of valid calls. A matching
set of names is not evidence that the original receiver was that model.
A key whose column type the schema reader leaves unread still names the key, with an untyped value. A model whose own file, or a module its class includes by name, calls update or update! on self with a hash or a splat gets no keyword sets: they do not cover that call.
The update and predicate reports use updates.rbs and predicates.rbs independently
of any generated fixture signatures.

[Association predicates](portable_predicates.rb) recognize a direct find
with a safe column read, or an any? block comparing a foreign key with
the argument's id. The declared belongs_to supplies a candidate input
class. Other objects may also answer id. This rule cannot prove argument
identity or the validity of arbitrary predicates. The portable probes
check positive calls, reject nil in place of each inferred model argument
and reject each update result used as a non-nil status.

### Controller entry conditions

[The dispatch model](../lean/Action.lean) proves when every reachable action
entry has a record on a fresh controller. A skipped filter leaves the
variable nil. A missing record in a bang lookup raises, and a performed
response stops the chain. Neither outcome enters the action. Run
projections.sh to compare all 48 combinations with Rails and SQLite.

[The portable adapter](../web/portable_actions.rb) recognizes one before_action
with literal only/except selectors and a private, single-assignment
finder. It records source locations, action names and conditional types.
The dispatched stage adds method-local ivar annotations to temporary
copies using predicates.rbs. Excluded actions retain a nullable type.
The probes check the receiver Steep reports in every supported action.
ActionChecks.lean checks each reported selector and nullability decision.

The proof assumes the extracted policy, standard lookup behavior and
framework dispatch. It does not cover manual calls, inherited filter
changes, dynamic mutation, or the correctness of the parser. Callback
source markers in the locked archive are evidence, not a semantics proof.

### Values returned by broadcast commands

[The portable effect experiment](portable_effects.rb) follows calls in
tail position to a fixed point. It keeps explicit early nil returns and
separately recognizes true tails with false exits. The commands stage
uses effects.rbs in a **test environment only**. It requires a literal
test adapter configuration and evidence in the locked Turbo and Action
Cable sources for the broadcast rule. It never runs the target tests.
The input types are hypotheses from literal and fixture arguments in
test source. Missing or conflicting arguments leave the result in the
report without emitting a method. Private helpers can propagate return
information without becoming public declarations.

[Broadcast.lean](../lean/Broadcast.lean) proves the condition for an array
result in a chain of guards ending in a subscriber lookup. The conformance
in projections.sh uses synthetic guards and real inline, async and test
servers. It waits for subscription acknowledgement before publishing.
A channel with no subscribers can return nil. With subscribers the
adapter can return a copy of the callback list. Array[top] leaves the
element type unresolved. The checks do not establish Turbo rendering
behavior, the truth of input hypotheses, or production transport types.
The report records source evidence and assumptions for these gaps.

### Scalar return types

The refined stage adds overloads for string slices starting at zero
with observed nonnegative literal lengths. It also specializes
Integer#clamp for integer or nil bounds and reads String#blank? from
the locked Active Support source. The inherited overloads cover other
calls. The probes require an offset past the end of a string to remain
nullable and a floating-point clamp bound to retain its possible float
result.

[Scalar.lean](../lean/Scalar.lean) proves the zero-offset rule for all modeled
string lengths and shows how an intervening write can invalidate a
guard on an attribute. The conformance covers empty strings, multibyte
characters, out-of-range and negative offsets, unbounded clamps and
inverted bounds. It demonstrates the guard counterexample by clearing a
nullable attribute on an actual Active Record object during conversion.
With a nil upper bound the clamp can still return an Integer. A local
snapshot preserves the earlier upper bound.

### Literal constants

The declared stage adds an RBS type for supported constants declared
directly in conventional models. It covers scalar literals and frozen
homogeneous arrays and hashes. The report records the initializer
location and flags candidates it cannot type. It checks visible writes
across the application sources, counting names conservatively when
qualified writes or reflective calls could refer to the same constant.
The rule assumes the ordinary implementation of freeze and stable
bindings outside those sources.

[Constant.lean](../lean/Constant.lean) models a frozen array of strings and
integers. It proves that appending to the frozen array or editing a
string in place preserves the sequence of element classes. The CRuby
conformance also demonstrates how rebinding the constant changes those
classes even when the original array was frozen. RBS tracks the
element classes and allows the values to vary.

### Readers initialized by parallel assignment

The constructed stage recovers constructors and readers of ordinary
Ruby classes with a single parallel assignment from a private helper.
The helper must return tuples of matching length and element types
along the recognized normal exits. The adapter records those exits
and the literal constructor arguments that suggest an input type.
It assumes normal Ruby dispatch and stable instance variables.
Any helper body outside the recognized return patterns stays unresolved.

[ObjectTuple.lean](../lean/ObjectTuple.lean) specifies the positional mapping
and the nil padding of short tuples. The generated checks compare
each reader in the RBS with the element at its slot on each recorded
exit. The CRuby conformance covers short, matching, long and differently
typed tuples. A separate Rails conformance shows that an association
projection can still include nil from an unsaved record even when the
database column has a NOT NULL constraint.

### Selecting from a nonempty tally

The tallied stage recognizes an early return on an empty array,
followed by tally and selection with max_by. Between tally and
selection it accepts empty local array assignments and early exits
whose conditions only read the collection sizes. It records the
guard and selection locations and adds the tuple type to the checker
copy. The target file retains its original contents.

[Tally.lean](../lean/Tally.lean) proves that tallying a nonempty input supplies
a pair for selection and models the nil result after clearing the
counts. The CRuby conformance also covers ties and an Array subclass that
overrides empty?. The inference relies on ordinary dispatch and stable
inputs through the guard and tally. It supplies no global max_by
overload.

### Optional numeric results

The parsed stage recognizes a private string conversion helper used in
a direct map followed by compact. It supports literal aliases that
return floats, and a regexp condition that selects to_f or nil. It
records the input evidence and each return location. The aggregated
stage annotates the resulting float array and the extrema and mean
under a recognized nonempty guard. These annotations stay in the
checker copy. The input domain still depends on the constructor
hypothesis.

[Numeric.lean](../lean/Numeric.lean) distinguishes absent values from finite and
infinite floats. Its classification of token cases is an assumption
checked by the CRuby conformance. A long decimal can overflow to infinity,
compact retains infinity, and rounding infinity to an Integer raises.
The generated RBS covers the class of the normal return values. It
makes no claim about finiteness or exception freedom.

### Numeric formatting

The formatted stage follows the local values of extrema and mean into
private methods called in string interpolations. It collects the
argument locations and checks normal returns for a restricted set of
numeric expressions and conversions. The signature describes Float
arguments and String results on normal return.

[Format.lean](../lean/Format.lean) models rounding for a bounded conformance domain
of exactly representable quarter increments. The CRuby conformance checks
ties in both directions, a literal alias, and rounding failures. It
also reproduces a finite Float overflowing during scaling. The Lean
model describes these cases without modeling the full floating-point
implementation or uniqueness of the inferred input domain.

The Steepfile reads the standard libraries the app requires by a literal `require` and that the rbs gem ships, and `date` when the app names `Date` or `DateTime`. `Open3.capture2e` also takes an environment hash and spawn options, as Ruby's own `Open3` does.

The check hands the checker the classes and modules the signatures declare, so a callback block such as `before_action do` reads as an instance of its class, as Ruby runs it.

Where a test file requires a gem's Minitest integration, such as `webmock/minitest`, the surface conformance requires it too, so the test cases list the methods it mixes into `Minitest::Test`.

A module that one declared class alone includes, directly or through another such module, runs on that class. The check declares it, when no contract does, with the methods its body and its `class_methods do` define, untyped, and the app modules it includes. Its defs read with that class and the module as self, its `class_methods do` with the class's singleton, and its `included do` block with the class's singleton.

With `fixtures :all`, every other file under `test/fixtures` gives the test case an accessor named by its path, with `/` as `_`. Its model is not settled, so it takes the set's labels or any String and returns untyped records.

The class that includes such a module includes the declared module too, so it answers the module's methods, such as the sign-in helpers a test helper module adds to the test case.

`ActionDispatch::IntegrationTest` also lists the public methods of `ActionDispatch::Integration::Session`, such as `response`, which its `method_missing` hands to the session.

A plain class body may hold `class << self` with defs and visibility calls, which Outline reads as the class's own methods. A module that extends itself, such as `module Oauth::McpServer; extend self`, is declared with its instance methods, since they run on the module.

An app helper runs in the app's view, which Rails builds from `ActionView::Base` with the routes' `url_helpers` and every app helper included (`ActionView::Rendering.build_view_context_class`; the archive markers say so). So a helper module's self is `ActionView::Base & Helper`, `ActionView::Base` lists what the conformance sees it answer, the routes contract gives it the route helpers, and each name a controller passes to `helper_method` is a view method, untyped.

A plain class may call Active Support's class attribute macros (`mattr_accessor`, `cattr_reader`, and the rest) with symbols and the options `default:`, `instance_reader:`, `instance_writer:`, and `instance_accessor:`. Each defines its reader and writer on the class and, unless an option is `false`, on instances, untyped; `Module` takes the macros themselves.

A concern that two or more declared classes include, and no module does, is declared with its methods and constants, untyped, and each class takes it with its ClassMethods. Its `included do` block and its defs read `self` as the union of those classes, so a call checks only where every one answers. A model that includes a concern whose `included do` calls `validates` takes those calls too: a call the contract does not cover leaves `validates` untyped on that model.

A module that some code mixes in where Outline does not see it gets no self from these rules: a call with a receiver, such as `ActiveStorage::DiskController.include M`, or one inside a block or a method, such as `class_eval do include M end`. It also runs on what that code names.

Action Mailbox is a library base like Action Cable: `routing` and the processing callbacks settle a mailbox, and the surface conformance lists the base's methods where the app locks `actionmailbox`. An untyped surface method takes `(*untyped)` with no `**untyped`, because with a keyword rest Steep reads a braceless hash such as `routing(/x/ => :inbox)` as keywords and refuses the Regexp key. A rest of positionals alone takes keywords as a hash.

A plain class may inherit a class from a gem the gem constant contract loads, such as `Parslet::Parser` or `SVG::Graph::TimeSeries`: the gem constant plan names each superclass the app does not define, and the skeleton keeps a class whose superclass the conformance found. The gem's private and protected instance methods are declared too, untyped, because a subclass calls them without a receiver. Parslet's `rule(:name) { ... }` defines the instance method `name` and runs its block on the parser, so the skeleton declares each rule untyped and gives `rule` a block whose self is the parser class's instance.

A model that no other contract declares, such as one whose table the schema contract leaves out, is declared as a skeleton under the superclass another contract declares, such as ApplicationRecord. Its validations and callbacks define no method, so they keep the body settled.

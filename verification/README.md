# Verification

Lean models, Ruby replays, and the pipelines that join them. None of it ships in the gem.
See [the research goals](../docs/goals.md), [the current plan](PLAN.md), and [the project skill](../.agents/skills/railscan-lean-verification/SKILL.md) for the workflow and a first fixture run.

## Layout

A file goes in the directory of the Ruby or Rails behavior its contract describes, not by the code under study (gem or app) and not by the pipeline that runs it.
A generator, its replay, its certificate writer, and its test sit together. Every Lean model sits in `lean/`, and generated certificates import it by its bare module name.
`check.sh` fails when a `.rb` or `.lean` file sits directly in `verification/`.

| Directory | What its contracts describe |
| --- | --- |
| [dependencies/](dependencies) | How locked gem code is fetched, verified, booted, observed, and counted |
| [returns/](returns) | What a method body returns: readers, projections, literals, branches, constructors, delegates |
| [models/](models) | What a model class declares: schema, enums, DSL commands, associations, concerns, typed ids, money |
| [queries/](queries) | What a relation or a record call returns: scopes, finders, selections, joins, aggregates, updates |
| [web/](web) | Controllers, actions, parameters, routes, cookies, redirects, responses, broadcasts |
| [testing/](testing) | The test environment and its assertions |
| [values/](values) | Plain value expressions: scalars, constants, objects, numerics, formats, durations |
| [signatures/](signatures) | Whether an app's own signatures agree with the booted app |
| [application/](application) | The static check of another Rails application and its core analysis |
| [shop/](shop) | The booted shop fixture run |
| [lean/](lean) | Every Lean model |

Entry points stay here: `check.sh` runs the core Lean models and replays, and `lean_smoke.sh` runs the shop smoke plan.

## Checking positional calls

Run `bash verification/check.sh` from the project root with Lean 4.24.0
and Ruby 3.4 with RBS installed. The check uses Lean's standard library.
It runs independently of a Rails boot and the gem's runtime.

[Positionals.lean](lean/Positionals.lean) defines a call by how many optional
and rest arguments it supplies in addition to the required arguments.
For one overload and one method, `correct` proves that the checker returns
no witness exactly when the method takes every permitted argument count.
`minimal` proves that a returned count is the smallest counterexample.
The proofs quantify over arbitrary natural numbers.

[Replay.lean](lean/Replay.lean) enumerates 48 shapes on each side. Each group
of required, optional and trailing arguments ranges from zero to two,
with and without a rest parameter. Trailing arguments need an optional
or rest parameter. [replay.rb](signatures/replay.rb) builds ordinary Ruby methods
for both sides, compares dispatch with the witness, and checks the verdict
against `FalseSignatures.refusals` using the target's actual parameters.
The source shape is constructed directly. This tests the Ruby implementation
on a finite corpus and assumes the extraction of shapes is correct.

The model excludes keywords, blocks, argument values and restrictions
inside method bodies. The next case is a method that receives keywords
as a positional hash. Omitting an optional keyword can leave a required
positional slot empty. A replay should distinguish that from a required
keyword and from a method declaring `**nil`.

## Measuring the shop dependencies

Run from the repository root with Ruby, Bundler, Prism, RBS, Minitest and curl.
Use a separate cache for each platform. Only the first command needs a network.
The archives stay outside the repository.

```sh
cache=$(mktemp -d)
ruby verification/dependencies/cache_shop.rb "$cache"
ruby verification/dependencies/inventory_test.rb
ruby verification/shop/shop.rb "$cache" > "$cache/shop.json"
```

The report lists every locked gem name once, its platform variants, direct
dependency status, selected archive and SHA-256. The scanner reads Ruby
files under lib/ from verified archives. It retains missing archives,
ambiguous selections, parse failures, native file paths and gems with zero
candidates. For the inventory alone run
`ruby verification/dependencies/inventory.rb test/fixture/shop/Gemfile.lock "$cache"`.
This experiment assumes a RubyGems lockfile with checksums.

The unit of measurement is a public method candidate reported by Outline
in one file. Reopenings can duplicate a method across files. Dynamic
definitions, native entry points, inherited methods, other load paths
and changes to visibility across files require a runtime comparison.
Parameter slots include rest and block parameters. Unknown value types
stay in the counts. No placeholder signatures are generated.

### First measurement

With Ruby 3.4.8 on x86_64 Linux, Bundler 2.6.9, Prism 1.5.2 and RBS 3.8.0,
the shop has 2 direct and 64 transitive dependencies. All 66 archives
matched. There were no parse failures. Thirteen gems contained potential
native sources or binaries. Three had no public candidates under lib/
(action_text-trix, io-console and rails).

| Measure | Count |
| --- | ---: |
| Public candidates | 27,264 |
| Conditional return types | 1 |
| Unresolved return types | 27,263 |
| Parameter slots with inferred value types | 0 of 24,159 |

The first version of [Readers](returns/readers.rb) handled zero-argument singleton methods in a
top-level module with a single literal or a read of a directly assigned
literal constant. It records the file, source lines and assumptions beside
each generated RBS fragment. The shop replay executes only the reviewed,
digest-pinned Rack version file. It parses the generated signature and
checks the observed call with RBS::Test. The real string passes, changing
the declaration to Integer fails, and an extra argument fails in both
Ruby and the checker. This is a method-level replay. The app has not been
type checked with the generated fragments alone.

[Readers.lean](lean/Readers.lean) proves the return type under stability of the
referenced binding in a small expression language. The Ruby AST translation,
constant resolution, active definition and correspondence between model
types and RBS are trusted. Both Lean and Ruby reproduce the counterexample
where a string constant is rebound to an integer.

## Static callers and the booted shop

Install the root and shop bundles from their lockfiles. From the repository
root, with the absolute cache path from the previous section, run

```sh
bundle exec ruby verification/shop/shop.rb "$cache" > "$cache/shop.json"
bundle exec ruby verification/shop/static.rb "$cache/shop.json"
(cd test/fixture/shop && bundle exec ruby ../../../verification/shop/runtime.rb "$cache/shop.json") > "$cache/runtime.json"
```

The locked versions (Prism 1.9.0, RBS 4.2.0, Bundler 4.0.18) reproduced the
initial counts before extending inference. [Static callers](shop/static.rb) uses Railscan's in-process
Steep 2.1.0 project with collection loading disabled and only the generated
Rack fragment. It accepts `Rack.release.upcase` and requires exact diagnostics
for an extra argument, an integer operation on the result and a misspelling.

[Runtime comparison](shop/runtime.rb) boots Rails 8.1.4.1 with in-memory SQLite.
It checks the lock digest and activated gem versions. Source attribution
uses installed paths. Reader matches also require the installed file digest
to match the archived Ruby source.
It samples directly defined public methods on named modules and classes
after eager loading. Anonymous owners, names outside the ASCII pattern and
methods without a gem path cannot be matched this way. The report counts
missing and outside paths separately. ObjectSpace can include stale classes
and the result depends on load order. A match compares gem, file, owner,
singleton flag and name. Parameter names and kinds are compared separately.

| Shop measurement | Count |
| --- | ---: |
| Public methods attributed to a gem at runtime | 16,263 |
| Unique source and runtime matches | 13,765 |
| Matches with different parameters | 17 |
| Source-only keys | 13,499 |
| Runtime-only keys | 2,498 |

Sixteen differences add an anonymous keyword rest parameter at runtime,
including middleware methods marked with `ruby2_keywords`. The other is
`Rails::Engine#isolated?`, whose delegate takes only a block at runtime.
[Forwarding probes](returns/forwarding.rb) check the keyword flag in all sixteen
methods at entry, using a positional hash with the same contents as a
control. A middleware with a required keyword also receives the value
through the full stack. The delegate accepts no arguments and rejects one.

[Forwarding.lean](lean/Forwarding.lean) covers the ambiguity of a positional
rest with an anonymous keyword rest, without trailing or named keyword
parameters. Ruby can give identical parameter lists for a method tagged
with `ruby2_keywords` and one declaring `**`. A keyword-only call can fill
a required positional slot in the former. The model proves exactly when
the same call witnesses a shortage in both interpretations. The Hegel
test in `test/hegel/false_signatures_test.rb` builds both Ruby methods
and compares their dispatch with the diagnostic over 300 generated cases.
The models assume ordinary argument binding and exclude the method body.

## Required associations

[Association.lean](lean/Association.lean) models a fresh lookup in one snapshot.
For a key matching the stored key, a result exists exactly when the key is
present, its target exists and the target passes the scope. The theorem
covers a single ordinary lookup. Caching, custom readers, concurrent changes
and translation from Rails metadata are outside the model.

The shop replay parses the committed Order signature and checks concrete
values with RBS::Test. A customer passes and a missing optional coupon passes.
Assigning nil leaves the order persisted. Reload restores the customer.
A restricted association hides the existing customer. Deleting the target
leaves the cached association populated, but a fresh find on the unchanged
order returns nil for customer even though customer_id is present. The shop
has no foreign key constraint on that column. This case exposed a violation
of the original non-optional reader. The generated reader now accepts both
a customer and nil. The replay also checks that it rejects an order.

## Instance readers and overrides

The extended scanner visits directly nested class and module declarations,
including instance and singleton methods. It skips duplicate direct definitions
and requires one literal expression or a local literal constant assignment.
The JSON contains individually parsed RBS fragments. A fragment describes
a direct implementation under its recorded assumptions. Loading every
fragment together would require resolving owners, inheritance and overrides.

| Extended measurement | Count |
| --- | ---: |
| Conditional direct return types | 846 of 27,264 |
| Unresolved source return types | 26,418 |
| Active owner, method, file, line and parameter match | 561 of 846 |
| Remaining conditional fragments without a match | 285 |
| Ancestor and descendant pairs with differing results | 40 |
| Ancestor signatures widened to bool in the runtime report | 37 |

All 40 differences were opposite boolean literals. For example,
`Mime::Type#all?` returns false while `Mime::ALL` is a subtype instance
that returns true. RBS::Test rejects the latter under the direct result.
The separate `readers.widened` entry accepts both values and rejects nil.
The Lean theorem `boolean_join` shows that a result set covers all booleans
exactly when it covers both literals. This does not establish that future
overrides return booleans. The report only compares known class ancestry.
Mixins, other overrides, load order and source changes can invalidate a
fragment. No fragment from this experiment is installed in the app.

## One reader environment

Install both bundles, populate the archive cache as above, and choose a
new output directory. Run the shell script outside Bundler.

```sh
bash verification/shop/shop_check.sh "$cache" tmp/shop-readers
bundle exec ruby verification/dependencies/environment_test.rb
```

The script writes source.json and runtime.json, then builds sig/readers.rbs
and sig/evidence.json. The snapshot records the source report digest.
Evidence includes both input digests, the signature digest, counts for
every gem, source lines, assumptions, widening decisions and exclusions.
The inventory retains candidates without type evidence.

[Assembly](dependencies/environment.rb) follows actual namespace and superclass paths,
stopping at Ruby core declarations. It avoids autoloads and checks the
constant still refers to the sampled module or class. The runtime audit
compares dispatch on named classes and modules, including mixins. Private
namespace components, missing parents, unavailable generic arguments and
unexplained overrides prevent emission. Each candidate has one primary
reason. For instance, an unknown override in a subclass can prevent a
literal return type from being inherited even when the ancestor body is
known.

| First assembly of 846 zero-argument readers | Count |
| --- | ---: |
| Emitted, including 34 widened boolean results | 518 |
| No unique active definition and matching source | 285 |
| Incompatible or unknown dispatch | 22 |
| Private constant on a required path | 18 |
| Missing type arguments for Hash | 2 |
| Unnamed or unbound superclass | 1 |

On the shop, two fresh boots produced byte-identical RBS with 332 class
and module declarations and 518 methods from 16 gems. Prism accounts
for 303 methods. The file contains no untyped placeholders. RBS validation
passed. [Steep callers](returns/callers.rb) loads all declarations together with
collection loading disabled. Each reader has a caller returning its
declared type, a call with one extra argument, and a caller claiming an
array of strings. The last claim conflicts with every zero-argument reader.
Two Rack errors bring the expected total to 1,038 diagnostics. The check
compares the complete list of file, line and diagnostic identifiers.

## Returning an argument

Run the same shop check with a new output directory. The second command
uses Lean 4.24.0. Neither command changes the app signatures.

```sh
bash verification/shop/shop_check.sh "$cache" tmp/shop-projections
bash verification/shop/projections.sh tmp/shop-projections
bundle exec ruby verification/returns/projection_test.rb
```

[Inference](returns/readers.rb) admits a single local read, including an explicit
return, with distinct required positional parameters. It skips destructuring,
optional arguments, keywords, rest arguments, blocks, assignments and
calls. For example, the SQLite adapter can use a method from
`ActiveRecord::ConnectionAdapters::SchemaStatements` that returns its
first parameter unchanged. The generated fragment for that module is

```rbs
def columns_for_distinct: [T] (T, top) -> T
```

The second slot accepts any value. Its value does not affect the result.
The first slot and the result share the same type variable. No argument
class was guessed from its name or from a few concrete executions.

| Stage | Result |
| --- | ---: |
| Ordinary and guarded candidates with a projected return | 36 + 4 |
| Unique active definition and source match | 28 |
| Ruby calls on those direct implementations | 140 |
| Projections in the combined environment | 18 |
| Required positional slots in emitted projections | 20 |
| All emitted methods, including zero-argument readers | 536 |
| Positive Steep cases | 572 |
| Negative Steep cases | 1,110 |

[Replay](returns/projection_replay.rb) reads the installed source again at the
live method location and checks the formal parameter names. It binds
the direct implementation to the class, an allocated instance, or an
object for a module method. Each of nil, false, an integer, a string
and an object must come back with the same identity. The runtime report
keeps successful replays even when an override or private constant blocks
the signature. For example, a direct call to FunctionalVisitor#terminal
returns its second argument, but a descendant has an unresolved override.

[Projection.lean](lean/Projection.lean) proves the check equivalent to matching
arity, valid indices and preservation of every possible membership predicate.
If two positions differ, distinct argument indices witness the error.
[The certificate writer](returns/projection_certificates.rb) parses the emitted
RBS again, extracts its arity and type variable position and pairs them
with the independent replay data. Each theorem in Certificates.lean
uses the zero-based index of its method in the emitted list of
sig/evidence.json. The kernel checks the resulting selection model.
Ruby and RBS parsing, installed source attribution and the translation
to indices remain trusted. Dynamic replacements after boot can invalidate
the assumptions.

The Steep probes check a polymorphic caller and separate integer and
string calls. They require failures for the opposite return types and
for missing or extra arguments. In a temporary copy, moving T to the
second slot of columns_for_distinct and updating the digest caused the
generated Lean theorem to fail. Steep also rejected both callers because
the unrelated argument was a symbol. Two independent shop runs produced
identical RBS and Lean files.

This environment covers 16 of the 66 locked gems and omits mixin
declarations. The tests above check isolated uses of the recovered methods.

## Stored constructor arguments

The same two scripts produce app/constructors.rbs, app/constructors.json
and app/Stored.lean. [Constructors](returns/constructors.rb) looks for a plain
class with one literal attr_reader and direct assignments from positional
parameters. It records the assignment, constructor and reader lines,
source digest, selected position and assumptions. A direct later write,
another reader definition or a recognized dynamic write prevents emission.
Six of the shop's nine explicit initializers were outside this subset.

The three matches are Money#cents, TypedId#value and ShippingQuote#carrier.
Money and TypedId preserve their first parameter. ShippingQuote preserves
its second positional parameter, with a String default only on omission.
Explicit nil is still nil. The generated generic classes express storage
behavior in an isolated environment. The application's handwritten integer
constraints on Money and TypedId are intentional API choices. These generic
declarations would conflict with the existing class arities and must stay
separate from the app signatures.

[Replay](returns/constructor_replay.rb) checks live owners and source locations,
the absence of an ordinary writer, and the observed subclass readers.
All 15 explicit values preserved identity. A reflective write and a singleton
override each broke the claim on every class. The scanner cannot exclude
arbitrary metaprogramming or changes after boot.

[Constructor.lean](lean/Constructor.lean) proves preservation across any sequence
of modeled writes to other fields while the reader stays unchanged.
The three generated proofs compare the stored position with the type
variable in each reparsed constructor declaration. The Ruby adapter checks
the private initializer, the reader and the default overload. Parsing,
field identification and the translation to slots are trusted. Swapping
both constructor signatures in a two-slot example failed the Lean check.

[Constructor callers](returns/constructor_callers.rb) tests all three interfaces
together with the gem signatures. Six positive cases and seven negative
cases matched expectations, including a call through Rack, Mail and TypedId.

## Measuring the whole shop

[Shop diagnostics](shop/shop_diagnostics.rb) copies only the Ruby sources under
app/ and test/ into an isolated project with collection loading disabled.
It checks that Steep visits the expected list of 33 application files and
three test files. The same files are measured ten times. diagnostics.json
keeps the inputs' digests and every diagnostic, including calls on untyped
receivers. This is an experiment with incomplete signatures. Success of
the script indicates a completed measurement. The app still has errors.

| Environment | Errors | Warnings | Calls on untyped receivers within warnings |
| --- | ---: | ---: | ---: |
| Ruby core | 100 | 244 | 118 |
| Core and 536 gem methods | 104 | 230 | 114 |
| Above plus three app classes | 96 | 210 | 103 |
| Above plus the shop query experiment | 101 | 163 | 81 |
| Above plus observed model declarations | 78 | 155 | 73 |
| Above with association scopes and extensions | 72 | 151 | 72 |
| Above plus recovered attribute conversions | 71 | 145 | 70 |
| Above with parameterized key classes and factories | 67 | 138 | 68 |
| Above plus two model concerns | 51 | 124 | 64 |
| Above plus test registration, assertions and setup helpers | 41 | 119 | 62 |

These counts include missing declarations, checker limitations and possible
program errors. A lower total alone establishes no correctness claim.
For example, adding gem declarations exposes four more errors in the
second run. The first experiment declaring new alone also exposed three
false parameter mismatches in initialize. Adding the actual private
initializer signatures resolved those. Adding the query subset exposes
five more errors overall. The checker can now name the model receivers but
lacks declarations for Rails macros such as belongs_to and attribute.

## Query paths and two ways to lose a non-nil value

[Model replay](models/models.rb) boots the shop on in-memory SQLite and inventories
attributes and associations. It writes app/models.json with input digests,
source locations, assumptions and counterexamples, plus app/models.rbs.
The 20 signatures are fixture-specific templates for exercised calls.
Only the enum labels come from the live mapping. Count these separately
from automatically recovered gem methods. The structural interfaces describe
a subset of query chains. In particular, rejecting an unknown status in a
query enforces the declared vocabulary. Rails can still query a raw value
outside that vocabulary. The typed id payload assumes ordinary database
decoding. Direct construction with arbitrary values is outside this contract.
[Callers](models/model_callers.rb) checks eight valid paths and ten negative cases.

[Enum](lean/Enum.lean) proves that ordered inverse lookup returns nil exactly
when no entry matches, and all labels round-trip exactly when distinct
labels have distinct codes. The model starts after adapter decoding and
uses string equality. SQLite accepts an unknown string in a NOT NULL
column. Both reload and pluck then give nil. With two labels for the
same code, assigning b and reloading gives a.

[Pluck](lean/Pluck.lean) characterizes the absence of nil in a projected SQL
result and proves what happens when an unsaved target with a missing
attribute is appended. In the shop, loading line_items and then calling
build changes pluck(:sku) from ["sample"] to ["sample", nil].
The SQL relation case assumes freshly decoded rows. Mutating a cached
record or using a custom projection needs separate analysis.

After generation, [the certificate checker](models/model_certificates.rb)
reparses the experimental RBS and the production fixture, checks their
reader and pluck types, and emits app/Status.lean. The theorem covers
every decoded string for this mapping, conditional on the Rails lookup
model and the trusted Ruby translation. Rails execution and the choice
between the SQL and loaded paths are observations. The production
signatures never enter the isolated Steep projects.

## Model declaration commands

[DSL tracing](models/dsl_trace.rb) observes the shop boot in a separate process.
It records calls directly from app/models to six selected macro names.
It checks the resulting attribute type, alias, association kind or primary
abstract class. [The generator](models/dsl.rb) checks the caller with Prism,
the loaded method's owner and parameters against the source inventory,
and the implementation file against the checksummed gem archive.
It writes dsl_trace.json, app/dsl.json and app/dsl.rbs.

Of 20 calls, 17 produce command overloads. The remaining two scopes and
one extension block stay in the report. The signatures use void because
the modeled use discards the result. These are observed combinations of
arguments for the shop. They cannot describe all valid calls in a changed
application, and a call that failed during boot cannot be recovered.
The typed id factory rule is specific to the shop's storage pattern and
assumes an unchanged class cache. Its type argument distinguishes
Order::Id from Customer::Id. Other type objects use nominal identity.

[Command checks](models/dsl_callers.rb) accept the 17 original calls and reject
14 mutations. These check the recorded contract. Rails itself accepts
some mutations. For example, using Order::Id.type for customer_id makes
an integer read as an Order::Id and raises TypeError on reading an assigned
Customer::Id. The tracing script replays this on a separate subclass.

[Commands](lean/Commands.lean) proves that a finite two-way membership check
is equivalent to equality of accepted patterns. The [translator](models/dsl_certificates.rb)
encodes the trace and independently reparsed command overloads with a shared
token table. CommandsShop.lean proves equality for the supported patterns
and exhibits the swapped key as a combination admitted by independent
parameter unions. This checks tuple preservation. Ruby extraction, the
translation to tokens, subtyping, inherited calls and Rails semantics
remain outside this proof. The whole-shop report retains new errors such
as the missing class method K.[] in the typed id implementation.

## Scope receivers and extension methods

[Scope replay](queries/scope_trace.rb) boots a fresh in-memory shop, creates orders
in reverse timestamp order and checks both association results. The lambda
runs on an Order relation. Coupon's block defines a method on an extension
module. The method itself runs on a collection proxy. Customer and Coupon
both have orders, yet only the latter proxy answers paid_total. A pending
order and an unrelated paid order test both filters. The saved-owner empty and nonempty
sums return Money with 0 and 30 integer cents respectively.

[Ordering rules](queries/scope_rules.rb) accept a parameterless lambda with a
single literal order call and check the column against its reflected target.
[The shop adapter](queries/scopes.rb) adds these two overloads and one guarded
extension template to scoped.rbs. The scope measurement replaces app/dsl.rbs
with this file. The project uses the existing Implements annotations for
the definition module and the proxy self. No Ruby file is removed.
The extension result, readers and supported order expressions remain
shop-specific. In particular the experiment does not type arbitrary SQL
aggregates or other query methods on those proxies.

[Call checks](queries/scope_callers.rb) cover three original declarations, three
consumers, both falsy returns and eleven mutations. Returning nil or false
uses the original relation. An integer, true and an object with order but
no relation API fail at runtime. SQLite rejects an unknown ordering column.
These failures are replayed in isolation. The accepted callback return type
is deliberately limited to the observed capability and the two fallbacks.

[Scopes](lean/Scopes.lean) proves the fallback rule for five abstract result
kinds and explains why a target alone cannot classify association-specific
extensions. [The bridge](queries/scope_certificates.rb) independently parses the
two RBS callback receivers and unions for ShopScopes.lean. The mapping to
abstract kinds assumes a relation with the required capabilities. The proof
does not establish SQL validity, model identity or Rails dispatch.

## The two zeros of an ungrouped sum

[Aggregate replay](queries/aggregate_trace.rb) found a counterexample to a
Money-only result for paid_total. Two owners with no orders yield different
values. For a saved coupon, SQL NULL goes through the decoder as zero and
produces Money.new(0). For Coupon.new, the association uses a relation
marked none. Its calculation returns the integer 0 immediately. Calling
cents on this result raises NoMethodError. An empty IN list still goes
through the decoder. Loading an association and building an unsaved
item does not add the item to the SQL sum.

[The rule](queries/aggregates.rb) checks the pinned Active Record calculations
source against the gem archive and the loaded methods. It matches four
conversion bodies structurally with Prism and checks the verified stored
argument of the wrapper constructor. Money.new("17") keeps its string
through cast and serialize. Successful deserialize of "17" constructs an
integer payload. There is no requirement that every string decode.
The overloads describe a restricted domain. The DSL and conversion
experiments continue to use isolated signatures.

For a synchronous ungrouped column sum without a block, the rule emits
Money[Integer] | 0 for the shop extension and its sum. Grouping returns
a hash and is outside this contract. The replay, method locations and
assumptions are in aggregates.json and aggregate_rule.json. The converter
signatures are in conversions.rbs. [Caller checks](queries/aggregate_callers.rb)
exercise five valid and five invalid return contracts, including a claim
that paid_total always returns Money.

[Aggregate](lean/Aggregate.lean) proves coverage and the exact range of the
abstract result for arbitrary integer inputs or a missing SQL result,
including the separate bypass path. [Certificates](queries/aggregate_certificates.rb)
reparse both RBS return unions and check them against this range. The
integers of this model are unbounded. The proof assumes successful SQL,
the reviewed Rails branch selection, and the Ruby conversion model. It
does not guarantee that each integer can be stored by a particular adapter.

## Table identity and payload types

[Key replay](models/id_trace.rb) checks each active subclass of TypedId against
the constructor inventory. Its inherited square-bracket factory calls new
without changing the argument. Both direct construction and casting an
existing key of the right class preserve the payload. A key of another
table raises TypeError. A Customer::Id constructed with "017" keeps the
string in memory. After an SQLite save and reload the payload is 17.
The experiment leaves the fixture's code and signatures untouched.

[Key signatures](models/id_signatures.rb) specialize the two class factories
and converters. The final measurement uses key_models.rbs and key_scopes.rbs
in place of app/models.rbs and scoped.rbs. Ordinary database key usages
specialize the payload to Integer. A directly constructed Order::Id[T]
preserves T, including a string or nil. The generic converter describes
only primitive inputs. The per-key interface adds the matching wrapped
input and specializes the result. Steep's choice of method in an
intersection depends on ordering, so [the caller check](models/id_callers.rb)
exercises both the generic and specific paths. This is a limited domain
for a reviewed converter source digest, not a rule for all key classes.
It assumes no later subclasses or factory replacements.

[Keys](lean/Keys.lean) proves preservation and rejection for abstract tagged
keys and compares two parser models on three-digit ASCII strings starting
with zero. The string cast uses decimal parsing. Deserialization calls
Integer without an explicit base. The smallest successful disagreement
in that domain is "010", yielding 10 and 8. Of 100 inputs per class, 8
agree, 56 yield different values, and 36 raise ArgumentError on decode.
[Replay comparison](models/id_replay.rb) matches all 200 results against Lean.
These are direct conversion calls. The corpus does not establish that a
database adapter feeds those strings to the decoder. The normal database
round trip above uses integer storage.

## Shared model concerns

[Concern replay](models/concern_trace.rb) distinguishes the module that defines
the class methods, direct hosts where included executes, records where
instance methods run, and relations where scopes run. Coupon and Customer
directly include Labelled. GiftCoupon inherits it and runs newest_first on
its own relation. Order alone includes Order::Printable. The probe checks
a nil note, two range endpoints and a note outside the printable interval.
It also replays an email read that succeeds only on Customer.

[Concern extraction](models/concerns.rb) checks the implementation of the three
Active Support hooks against the archive inventory. It collects the bare
reader calls in string interpolations. Every host must supply the reader.
The resulting type includes each host's result and nil for these readers.
Only the two exercised scope and class method patterns are supported.
The installation interface supplies the commands used in the included
block, without restricting scope calls elsewhere on the model.
A temporary source copy adds an implements comment at the class_methods
block of Labelled. Its endless method has no separate line for a self
annotation. The module's self interface supplies that information.
The original fixture and all source line numbers are preserved.

[Callers](models/concern_callers.rb) check the concern bodies, six uses, four
invalid consumers and four mutations inside the concerns. An additional
consumer exercises the localized model name. The replay installs an array
translation through the standard I18n backend and records the Active Model
and I18n method sources for comparison with the locked archives. The model
name returns the array, and interpolation still produces a String. The RBS uses `top` for
`label_prefix`, and Steep rejects a consumer that promises String for it.
The experiment assumes the observed hosts, model attributes and standard
model name dispatch.
[Concern](lean/Concern.lean) proves a coverage test for optional reader
definitions and the need to include each host's possible return tags.
[The bridge](models/concern_certificates.rb) checks the shared id, note and
status signatures, the missing email reader on two hosts and the
counterexample to a String-only translated result. It abstracts enum
labels to strings and uses the observed attribute set.

## The test environment

[Test replay](testing/test_trace.rb) runs both original OrderTest cases through
Rails and Minitest autorun on an in-memory copy of the schema. The test
process loads the schema before rails/test_help and disables automatic
schema maintenance for this process. The after-run hook requires both
setups, two successful test bodies and three total assertions. The
registered blocks execute on OrderTest instances. The test helper returns
a Customer. Time.current is exercised with and without a default zone.

[Contracts](testing/test_contracts.rb) check the active methods against the gem
archives. Nine appear directly in the static inventory. Active Support
defines test under an unless defined?(Spec) guard. The additional
declaration requires a matching owner, parameter list, live source line,
reviewed digest and conditional syntax. These are separate test-specific
contracts. The original gem coverage count stays unchanged.
The shop setup uses single-record create! and an order association whose
interface combines its original listing extension with the exercised
creation call. The last measurement uses test_scopes.rbs in place of
key_scopes.rbs and adds testing.rbs.

[Caller checks](testing/test_callers.rb) reject nine mutations while retaining
the original tests and helper. Equality arguments are independent. In
this Minitest version 1 equals 1.0 but expecting nil fails even for nil.
An empty array passes assert_empty and accounts for two assertions.
The public empty? interface is conservative. Minitest also accepts a
private empty? through __send__, as the replay demonstrates. The tested
domain includes block-based registrations and optional string messages.
It does not cover method-name setup hooks, deferred messages or all
ways a Ruby test can be registered.

[Assertions](lean/Assertions.lean) models normal returns and assertion failures
for observed predicate inputs. [The certificate bridge](testing/test_certificates.rb)
checks the generated true result types and the outcomes and assertion
counts of seven live probes. The proof assumes Ruby's reported equality,
nil and emptiness inputs. It makes no claim that well-typed assertions
will pass, or that arbitrary user predicates terminate.

## Branch-dependent gem declarations

[Guarded extraction](returns/guarded.rb) scans the same 2,630 library files in
all 66 archives during the ordinary inventory pass. It follows named
classes and modules, singleton class bodies and nested if, unless and
case branches. It records lexical guards and source locations without
evaluating predicates. It skips dynamic module bodies, methods nested
inside methods and definitions with arbitrary receivers.

[Selection](returns/guard_selection.rb) requires a single active public observation,
one source definition of that name on the line, a matching file digest
and matching parameters. It keeps the ordinary inventory separate. The
guarded section of runtime.json records each decision and all gem totals.

| Shop application boot | Count |
| --- | ---: |
| Definitions under guards | 305 in 36 gems |
| Distinct gem, path, owner, receiver and method keys | 250 |
| Already represented in the ordinary owner and method inventory | 43 |
| No public observation | 190 |
| Different definition line | 24 |
| Additional active methods | 48 in 14 gems |
| Parameter slots in those active methods | 31 |
| Active methods with inferred results | 2 |
| Additional emitted methods | 1 |

The 48 selected definitions account for 48 of the 2,498 runtime-only
keys in the original comparison. The combined environment examines
27,264 ordinary candidates plus those 48 live definitions. It emits
536 methods in 17 gems. Adding the JSON namespace removes one unknown
constant warning. The 36 checked files and the final error count stay
the same. Active Support's conditional test registration is separately
matched in the test process.

In this Ruby boot JSON::Ext.shareable_lambda returns its argument.
The other branch has identical parameters in the same file. Checking
the live line selects the identity implementation. TZInfo's untaint
also preserves its argument, but its owner is a private constant. The
generator retains that rejection. Run the checks again on a changed
Ruby version, feature set or boot configuration.

[Guard](lean/Guard.lean) proves the eligibility decision and uniqueness of
the matched stamp. [The certificate generator](returns/guard_certificates.rb)
checks each of the 305 decisions using tokens for digests and parameter
lists. Ruby supplies the method keys, line uniqueness, grouped observations
and ordinary inventory. Neither Lean nor the scanner predicts which
predicate a future application will take.

## Dynamic methods in the shop

[A separate boot](shop/dynamic_trace.rb) records calls to Active Support's
delegation and callback generators. It matches a live method back to
the reference observation by owner, visibility, source location, digest
and parameters. [The audit](returns/delegates.rb) checks file digests against
the locked archives. See `dynamic_trace.json` for each wrapper, target
or override, and `delegates.json` for the positional decisions.

| Runtime-only keys after branch selection | 2,450 |
| --- | ---: |
| Delegates examined on Order or Customer#orders | 256 |
| Callback methods linked to a definition event | 160 |
| Other origins still to investigate | 2,034 |

The 160 include 26 aliases. Installing a callback can redirect the
runner to the bang method, even on a descendant. The replay first
observes a block result and nil without a block. After installing a
before callback that throws `:abort`, the same receiver returns false
without yielding. A trace describes the callback state at observation time.

On Order, find, find_by and find_by! have overriding implementations.
Of 253 remaining targets, 13 have keywords outside this experiment.
For 213 open forwarders and 27 single-argument setters, [Lean](lean/Delegates.lean)
checks inclusion through both positional parameter lists. For 140 of
these 240 pairs, the wrapper alone accepts more argument counts.
[Certificates](returns/delegate_certificates.rb) check the smallest rejected
count for each such pair and compatibility for the rest.

Seven replayed calls fail with the predicted arity error, including
limit with zero arguments and first with two. Two more calls to reorder
with no arguments fail inside the body despite passing both binders.
The model assumes unchanged forwarding and stable dispatch on the
sampled receiver. It cannot determine argument values, return types or
body preconditions. No new RBS is emitted from this evidence alone.

## A guard inside the delegated body

[QueryBodies](queries/query_bodies.rb) matches the active source line and original
method name against the archived QueryMethods file. It looks for a named
rest parameter, a leading argument check, a final call on spawn and a
unique bang definition ending in self. The check happens before blank
elements are removed. The [shop replay](queries/query_replay.rb) exercises
32 paths on Order and Customer#orders, including the left_joins alias.
All reject zero arguments. Order.reorder(nil) succeeds.

For five column methods and six association methods on each receiver,
the replay supplies each candidate symbol separately and loads the SQL
result. It checks the guard and bang calls and the identity of the
returned relation. An absent association passed to joins can survive
construction and fail on load. The other ten paths retain a reason for
missing argument evidence. See `query_bodies.json` and `query_replay.json`.

[QueryContracts](queries/query_contracts.rb) emits 22 partial declarations in
`queries.rbs`. The shop adapter adds the proxy interface in
`query_scopes.rbs`. The [consumer test](queries/query_callers.rb) accepts all
126 single-symbol cases and rejects 66 mutations. The 36-file diagnostic
set is unchanged. These contracts describe a finite subset of valid
calls. They omit other valid forms including multiple arguments, nil,
hashes and SQL expressions. They assume the same schema, dispatch,
SQLite configuration and model associations. A relation result alone
does not certify the selected attributes or the effect of grouping.

[QueryBody](lean/QueryBody.lean) models the guard before normalization,
preservation of the model on a successful bang operation, and failure
after the guard. [Certificates](queries/query_certificates.rb) reparse each RBS
argument union and check that every emitted symbol has a replay on the
corresponding receiver. They assume Ruby supplies truthful observations.
The body recognizer is syntactic. Lean does not verify arbitrary Ruby
control flow, clone semantics, SQL validity or future query success.

## Selected columns on a named scope

[The SQL replay](queries/selection_trace.rb) seeds placed and unplaced orders.
It records the anonymous owner of newest_first and checks that neither
Order instances nor Order.all expose it. A checker-only module called
Order::PlacedExtension gives the block an implementation target in the
temporary copy. It introduces no constant in the running application.
[The generator](queries/selections.rb) matches the exact shop definition and
checks the installed query and named scope files against the archives.

Starting from Order.placed, a single status or total symbol passed to
select starts or extends an explicit projection. Reselect replaces it.
Joining customer and ordering through newest_first preserve the selected
columns. The default and both-column states have the same two readers,
but only the latter retains total on a subsequent select(:status).
The generated interfaces distinguish all four states. In the sample,
unselected id returns nil while reading an omitted total or status raises
ActiveModel::MissingAttributeError. Select with a block yields an array
and is outside the generated signatures.

[The caller checks](queries/selection_callers.rb) agree with 48 reads after
24 transitions, including 16 missing attributes. They also reject
newest_first on an ordinary record and two more invalid chains. Checking
the original scope body removes two errors and one warning across the
same 36 files. The remaining 39 errors and 118 warnings include 62
untyped calls. The selected stage adds no new diagnostics.

[Selection](lean/Selection.lean) proves that the finite state transition
agrees with a list of selected columns for arbitrary sequences of the
six modeled operations. [Certificates](queries/selection_certificates.rb)
compare all 24 generated RBS transitions and their reader sets with the
model and SQL observations. The theorem assumes a fresh base relation,
stable extension dispatch, ordinary join semantics and simple column
symbols. It concerns available readers after a successful first! call.
It does not guarantee a row exists, prove SQL generation, or describe
mutated records, aliases, eager loading, merges or a different schema.
Reader result types use the shop enum and integer-backed Money decoder.

## Joined projections and later association reads

[The join replay](queries/join_trace.rb) creates orders with matched and missing
targets. It exercises two direct belongs_to associations, three join
methods and five qualified pluck calls per combination. It compares
fresh and loaded relations, checks both positions of the returned tuples
and records the actual decoders. The output includes the emitted SQL,
the join target source, the schema digest and the pluck implementation.

[The generator](queries/joins.rb) refines the Order class calls in `joined.rbs`.
It keeps the existing union overload for callers without a single known
association. For example, the following two queries have distinct types.

| Qualified projection | Result |
| --- | --- |
| `Order.joins(:customer).pluck("customers.name")` | `Array[String]` |
| `Order.left_joins(:customer).pluck("orders.id", "customers.id")` | `Array[[Order::Id[Integer], Customer::Id[Integer]?]]` |

The target's own nullable email column stays optional even on an inner
join. A base column gains no extra nullability on a left join. The
[caller checks](queries/join_callers.rb) accept 33 uses and reject 16 incorrect
types. The scope of these overloads is the shop SQLite schema, the
observed decoders, unmodified queries, qualified column strings, and
ordinary synchronous SQL. Changes to joins, scopes, aliases, decoding
or constraints require new evidence.

The association reader remains nullable. Deleting a customer after the
join removes the order from a new inner result, whereas the left join
still emits a row with a NULL target. The earlier record returns the
cached customer after a read or preload. A cold or reset association
returns nil, and reloading the association clears the cached customer.
Omitting the foreign key in a partial select can raise a missing
attribute error before any lookup.

[Joins](lean/Joins.lean) proves the exact possibility of NULL when column
nullability and join matching are the only constraints. The cache model
assumes an unchanged in-memory key and separates a match at query time
from visibility at read time. [Certificates](queries/join_certificates.rb)
reparse each qualified return type and check the 42 positions against
the model and 12 deletion traces against the cache rule. Ruby supplies
the dispatch, schema flags, decoder identities and observations.

## Candidate model receivers in the shop

[The consumer trace](queries/consumer_trace.rb) records public methods on seven
loaded models, including a model without a table. [The scanner](queries/consumers.rb)
collects direct calls on required arguments and a simple constructor
store in Checkout, Restock and ReceiptPrinter. It stops attributing
calls to a local after its first simple reassignment. The scanner is
limited to these bodies. It does not analyze arbitrary control flow,
dynamic delegation or callers outside the observed model set.

[Receivers](lean/Receivers.lean) proves exact filtering within that inventory
and monotonicity under new requirements. [Certificates](returns/receiver_certificates.rb)
check all six candidate lists. These are necessary name constraints for
explicit methods. Neither uniqueness nor membership proves the semantic
type of a Ruby argument. The signatures for the three services are
shop-specific templates with explicit assumptions in consumers.json.

For example, Restock can read orders from Customer, Coupon and GiftCoupon,
and skus can read line_items from either Customer or Order. The same
orders method on Coupon is insufficient for Checkout.place. Creating an
order there fails validation for the missing customer. ReceiptPrinter.lines
uses a separate interface requiring a Money total with an integer payload.

The [consumer check](queries/consumer_callers.rb) rejects six bad calls and
identifies a failure in the original ReceiptPrinter.latest. Deleting the
customer after the inner join makes last_order a call on nil. A guarded
copy using safe navigation passes and restores the next two checks.
The original fixture stays unchanged. Across all 36 files, the experiment
reduces untyped calls from 62 to 35 and warnings from 118 to 88. Errors
rise from 39 to 40 with the reproduced failure as the only new diagnostic.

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

[The static adapter](application/portable.rb) reads Ruby files under app, test and
lib, a literal db/schema.rb and Gemfile.lock. It does not boot the app,
load its Gemfile, read its RBS or Steepfile, or use the shop templates.
It checks the identical Ruby file list at each stage. It records both raw
diagnostics and distinct entries after comparing path, line, column,
severity, diagnostic code and message. A failed overload may report
the same nested error repeatedly. Use distinct counts for comparisons.

Pass an isolated archive-check output as a fourth argument to typecheck
the same files with both generated environments.

```sh
bash verification/application/portable_check.sh /path/to/app /path/to/cache tmp/combined tmp/archive-checked
```

The linkage checks the application lock, archive identities and replay
digests before it imports dependency declarations. Identical method
declarations are included once. A conflicting declaration stops the
linkage with its owner and method name. The run emits `combined.rbs`,
validates it without an RBS collection, and records `with_dependencies`
alongside the application-only diagnostics. Newly checkable calls can
also point to an observed method with no emitted signature. The report
keeps those diagnostics and records the observed source location.
Bundles with constructor observations also import their generated generic
constructors and readers after reproducing both the RBS and its evidence
from the verified replay. Older bundles without constructor observations
remain usable. The composition report counts attribute readers and checks
that reopened classes agree on their type parameters.

The application surface uses the conventional `config/environment.rb`
bootstrap to type `Rails.application` in application code. The replay
observes `nil` before registration and the configured application after
boot. Verified path helpers are attached to the application's own route
set. A direct `include Rails.application.routes.url_helpers` on a top-level
class can also receive instance signatures. The replay compares calls on
the helper module and an instance that includes it. The projection checks
the source location and skips visible local overrides and competing mixins.
A constructor with one required argument and a sole direct assignment of
that argument receives its exact call shape. The argument accepts any value
at construction time. Whether the value is suitable for a later route call
remains a separate condition.
A custom configuration reader is emitted for a used, unique literal
assignment when the replayed configuration class has no method with
that name. An already declared class can also receive signatures for
singleton methods that directly return a known config reader or pass one
positional argument unchanged to a known route helper.

[Schema readers](models/portable_schema.rb) require a conventional top-level
ApplicationRecord hierarchy, matching snake-case stems with a simple
plural s, and visible keys for direct associations. They rely on ordinary
Rails dispatch, no later redefinitions and standard column codecs.
Explicit attribute overrides and unsupported storage stay unresolved.
Even a required column can be nil on an unsaved record. A collection
interface only models the listed overloads. Missing calls can be coverage
gaps. Conditional readers are not certified facts about a running app.

[Test contracts](testing/portable_tests.rb) inspect locked Minitest and Rails
sources and direct subclasses. The top type on assertion inputs permits
arbitrary observed values, without supplying a type for their own calls.
The return true describes normal completion only. [AssertionPath](lean/AssertionPath.lean)
proves propagation through finite tail-call chains, assuming no early
normal return. [Certificates](application/portable_certificates.rb) compare these
results with the emitted assertion types. Guard selection, test loading,
method lookup and syntax extraction remain assumptions. The test adapter
requires minitest, activesupport and actionpack.

[Coverage probes](application/portable_probes.rb) introduce a deliberate error inside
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

[The flow adapter](application/portable_flow.rb) emits a separate `flow.rbs` containing
the previous stages plus single-column find_by and find_by! overloads
on classes and collection interfaces. String columns can retain their
type through simple strip and case conversions under standard String
dispatch. [Direct returns](application/portable_returns.rb) recognize association
lookups by a column of matching type and block filters with no explicit
break or return. The result describes successful execution. It does not
guarantee that a row is present or that a predicate can never fail.

With a direct fixtures :all in the conventional test helper, the adapter
reads literal top-level fixture labels as YAML syntax. It never evaluates
ERB. It assumes inline ERB values do not change the document structure.
Only single-label calls are typed. In a single setup block, direct stores
can feed subsequent collection lookups. Conditional stores and repeated
writes do not establish a binding. The test-class declarations assume
successful setup, no reads before it, and no indirect changes. Controller
callback ordering is outside this rule.

[Finder](lean/Finder.lean) separates a nil result from a missing row that
raises and proves that filtering cannot add an element. [The checker](queries/finder_certificates.rb)
reparses both finder overload sets and confirms the owner, required
keyword names and nilability decisions. Ruby supplies dispatch and column
evidence. The controlled [Rails replay](queries/finder_replay.rb) in shop_check
checks a missing row and a matching row on both receivers, normalization,
reload identity and collection filters. The portable run itself stays
static and checks each setup binding and each model's finder distinction
with positive and negative Steep probes.

### Transaction status and model commands

[Update](lean/Update.lean) models six paths for one save without an enclosing
transaction. It proves the exact set of normal return values for these
paths and identifies when a true status can coincide with a rollback.
The model distinguishes a callback throwing :abort from a callback
raising ActiveRecord::Rollback. It assumes the usual Active Record
transaction wrapper and no application replacement of the write method.

The [shop replay](queries/update_replay.rb) receives 24 cases from Lean through
projections.sh. On each path it checks the result or exception and
reloads a stored marker to detect whether the save persisted. It also
compares observed values with every generated overload in the shop
record interface. A rollback during the update can return nil. Rolling
back at before_commit can return true while leaving the old row in place.
A rollback raised after the commit cannot undo the write.

[The static adapter](queries/portable_updates.rb) collects nonempty sets of
keyword names used at update sites. It intersects each set with the
model's supported columns and standard writer domains. It assumes
ordinary Rails coercions and emits a subset of valid calls. A matching
set of names is not evidence that the original receiver was that model.
The update and predicate reports use updates.rbs and predicates.rbs independently
of any generated fixture signatures.

[Association predicates](application/portable_predicates.rb) recognize a direct find
with a safe column read, or an any? block comparing a foreign key with
the argument's id. The declared belongs_to supplies a candidate input
class. Other objects may also answer id. This rule cannot prove argument
identity or the validity of arbitrary predicates. The portable probes
check positive calls, reject nil in place of each inferred model argument
and reject each update result used as a non-nil status.

### Controller entry conditions

[The dispatch model](lean/Action.lean) proves when every reachable action
entry has a record on a fresh controller. A skipped filter leaves the
variable nil. A missing record in a bang lookup raises, and a performed
response stops the chain. Neither outcome enters the action. Run
projections.sh to compare all 48 combinations with Rails and SQLite.

[The portable adapter](web/portable_actions.rb) recognizes one before_action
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

[The portable effect experiment](application/portable_effects.rb) follows calls in
tail position to a fixed point. It keeps explicit early nil returns and
separately recognizes true tails with false exits. The commands stage
uses effects.rbs in a **test environment only**. It requires a literal
test adapter configuration and evidence in the locked Turbo and Action
Cable sources for the broadcast rule. It never runs the target tests.
The input types are hypotheses from literal and fixture arguments in
test source. Missing or conflicting arguments leave the result in the
report without emitting a method. Private helpers can propagate return
information without becoming public declarations.

[Broadcast.lean](lean/Broadcast.lean) proves the condition for an array
result in a chain of guards ending in a subscriber lookup. The replay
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

[Scalar.lean](lean/Scalar.lean) proves the zero-offset rule for all modeled
string lengths and shows how an intervening write can invalidate a
guard on an attribute. The replay covers empty strings, multibyte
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

[Constant.lean](lean/Constant.lean) models a frozen array of strings and
integers. It proves that appending to the frozen array or editing a
string in place preserves the sequence of element classes. The CRuby
replay also demonstrates how rebinding the constant changes those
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

[ObjectTuple.lean](lean/ObjectTuple.lean) specifies the positional mapping
and the nil padding of short tuples. The generated checks compare
each reader in the RBS with the element at its slot on each recorded
exit. The CRuby replay covers short, matching, long and differently
typed tuples. A separate Rails replay shows that an association
projection can still include nil from an unsaved record even when the
database column has a NOT NULL constraint.

### Selecting from a nonempty tally

The tallied stage recognizes an early return on an empty array,
followed by tally and selection with max_by. Between tally and
selection it accepts empty local array assignments and early exits
whose conditions only read the collection sizes. It records the
guard and selection locations and adds the tuple type to the checker
copy. The target file retains its original contents.

[Tally.lean](lean/Tally.lean) proves that tallying a nonempty input supplies
a pair for selection and models the nil result after clearing the
counts. The CRuby replay also covers ties and an Array subclass that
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

[Numeric.lean](lean/Numeric.lean) distinguishes absent values from finite and
infinite floats. Its classification of token cases is an assumption
checked by the CRuby replay. A long decimal can overflow to infinity,
compact retains infinity, and rounding infinity to an Integer raises.
The generated RBS covers the class of the normal return values. It
makes no claim about finiteness or exception freedom.

### Numeric formatting

The formatted stage follows the local values of extrema and mean into
private methods called in string interpolations. It collects the
argument locations and checks normal returns for a restricted set of
numeric expressions and conversions. The signature describes Float
arguments and String results on normal return.

[Format.lean](lean/Format.lean) models rounding for a bounded replay domain
of exactly representable quarter increments. The CRuby replay checks
ties in both directions, a literal alias, and rounding failures. It
also reproduces a finite Float overflowing during scaling. The Lean
model describes these cases without modeling the full floating-point
implementation or uniqueness of the inferred input domain.

## Required arguments with a literal result

The inventory also recognizes methods with required positional arguments
whose body returns one literal or executes a bare return. The generated
signature promises the written number of arguments using top for each
ignored value. The return type comes from the literal. The optional
argument extension below covers literal defaults. Keywords,
destructuring and effectful expressions stay outside this rule. A runtime override with a different arity blocks emission even
when its result would fit the same boolean type.

The shop runtime check reopens the installed source at the matched
method location and replays the direct method with five classes of
inputs, plus calls with too many and too few arguments. Steep checks
each emitted method against calls with matching and mismatched arity
and result use. [LiteralMethod.lean](lean/LiteralMethod.lean) proves the
result is unchanged when the argument count stays fixed and checks
whether a literal result fits the declared type. The certificate
compares the live observations with the emitted RBS. Source
attribution and the absence of later dispatch changes remain
assumptions.

## Returning the receiver

The inventory recognizes a direct self expression or an explicit
return self. It retains the declared positional arity and emits the
RBS self type. Runtime replay checks object identity using the bound
implementation. For classes with disabled allocators it uses core
singleton values or existing instances. A missing replay receiver
leaves the signature unresolved.

[ReturningSelf.lean](lean/ReturningSelf.lean) models a direct receiver
return and shows that returning a fixed object fails for a distinct
receiver. The CRuby and Steep tests cover an inherited instance
method, an inherited class method and chaining into methods on the
subclass. The generated certificates check the declared arity and
self return against the replay evidence. They rely on the installed
source and on observed dispatch continuing to hold after boot.

## Empty method bodies

A method with no body returns nil when execution reaches the empty
body. The inventory recognizes this shape for zero arguments and for
required positional arguments. The same analysis extends to literal
optional arguments as described below. At runtime, replay
locates the installed empty definition and tests matching and
mismatched arities. The literal certificates include the emitted
nil results and check them against the observed arity.

Subclass or mixin overrides are checked separately. A method can
return nil on the base implementation and a value on an override.
The environment reports an unresolved dispatch when the live
definitions do not support the base declaration.

## Optional positional arguments

For a fixed literal result, a trailing optional positional argument
with a scalar literal default becomes ?top in the generated signature.
The inventory records the location and type of the default expression.
Calls with nonliteral defaults and other parameter forms remain
unresolved. Runtime replay checks every accepted arity and rejects one
above the maximum and one below the minimum when that count exists.
The Steep probes check both full and omitted arguments.

The literal certificates read the required and optional parameter
lists back from RBS and compare the resulting arity range with the
replay evidence. Lean checks the result contract across the range and
shows how changing an optional slot to required rejects an earlier
valid call. The dispatch audit compares parameter kinds as well as
counts because overrides with the same number of written parameters
can accept different calls.

## Fixed results with keyword arguments

The inventory adds named required keywords and optional keywords with
scalar literal defaults to fixed-result signatures. The generated RBS
keeps the names and omission rules. The dispatch audit compares names
and parameter kinds to catch overrides that change the accepted calls.
Keyword rest arguments and nonliteral defaults stay outside this rule.

The Ruby replay covers the required keys alone, all keys and each
optional key with the required ones. It also rejects calls that leave
out a required key or add an unknown key. Steep checks analogous calls
using the emitted RBS. The literal certificate compares the RBS keys
with the recorded installed definition and uses the Lean keyword model
alongside the positional arity range. A standalone test exercises Ruby
and Steep even when the shop boot has no matching keyword candidate.

## Stored arguments in dependencies

The archive inventory recognizes a reader backed by a constructor
assignment from a positional parameter. The class must be plain and
declared at the top level or inside modules. The inventory records the
file digest, constructor and reader positions, selected argument
slot, and multiple lexical definitions.

The shop checks the already loaded constructor and reader against
the archive locations and replays identity with five different
values. Known subclasses, changed dispatch, private namespaces and
owners already declared in the generated RBS can block emission.
The dependency storage file adds a type parameter for the value and
is validated alongside the reader environment.

Steep checks each generated constructor and reader as a polymorphic
pair and rejects a result used as the wrong type. The generated Lean
checks use Constructor.lean to confirm that the constructor and
reader share the original argument slot. The preservation claim
assumes ordinary construction and no later write or method replacement.

### Several readers on the same class

Multiple literal attr_reader declarations can share a constructor
signature. For a class with required positional arguments, the
assembler introduces one type parameter per distinct stored slot.
Readers of the same slot share a type parameter. Other readers can
remain unresolved. The replay varies one slot at a time and checks
all inferred readers against the corresponding objects.

The generated Lean certificate extracts the type variable on each
reader, maps it through the class and constructor types, and compares
the resulting position with the source observation. This also rejects
an accidental swap of two readers whose types are individually valid.

### Explicit readers and unrelated initial values

A public parameterless method that reads one instance variable can
serve as a reader even when its name differs from the variable name.
The signature keeps the method name. The evidence records the field
and constructor slot separately, and the replay checks for writers
under both names.

The constructor can initialize other fields with scalar literals or
empty collections. The selected field still requires a direct
parameter assignment. Calls and later writes keep a candidate
outside the inferred subset. Competing class definitions remain
unresolved when the archive alone cannot select one safely.

## Literal returns on several branches

The leaf inference also accepts an if or unless whose guard is a
direct read of a positional parameter or instance variable and
whose branches return supported literals. It recognizes leading
conditional returns of literals. A missing else contributes nil.
The inventory records the guard tree and the source locations of
each branch. Conditions with method calls, embedded returns and
assignments stay outside this rule.

The shop replay varies the guard values and checks the result
against the selected leaf. A replay that would need to modify live
class state stays unresolved. The dispatch check accepts a narrower
literal return from an override when the parameter shapes still
match. [BranchReturn.lean](lean/BranchReturn.lean) proves that every
execution of the modeled tree returns one of its leaves. Generated
certificates check that the RBS covers them all.

## Returning tuple elements

The inventory recognizes a fresh array literal or a return with
several values when every element is a scalar literal or a direct
read of a required positional argument. It records each element's
source location and argument slot. The resulting RBS uses a type
variable for each returned argument, preserves the order of tuple
elements and shares the variable when an argument occurs twice.
Other positional arguments use top. Splats, calls and default
expressions stay outside this rule.

The shop replay checks the installed method, varies one argument at
a time and checks identity for the projected values. It also checks
array length and that repeated calls return distinct arrays. The
Steep probes use the declared tuple and reject a wrong result type.
[DependencyTuple.lean](lean/DependencyTuple.lean) proves that the model
preserves the tuple when the recorded slots and literal classes
match the generated RBS. A swapped slot supplies a counterexample.

## Returning hashes with fixed keys

A hash literal with distinct symbol keys can supply a record type
when its values are scalar literals or direct reads of required
positional arguments. This includes shorthand values such as id:.
The report preserves the source locations and the argument slots.
Key order is irrelevant to the RBS contract. Duplicate keys, computed
keys and splats stay outside this rule.

The Ruby replay checks the exact key set and the identity of values
derived from arguments. The report records a separate replay and
certificate for each emitted record. [DependencyRecord.lean](lean/DependencyRecord.lean)
checks that the declared keys and values agree with the replayed
shape and rejects duplicate keys and renamed keys.

## Returning a local binding

A sequence of direct local assignments can preserve the origin of a
returned value. The initial bindings are the positional parameters.
Each assignment copies a local binding or stores a scalar literal.
A later assignment to a name replaces that name's binding without
changing previously copied values. The inventory records the
assignments and the returned name alongside their source locations.

The replay checks positional identity or the literal return type
against the installed method. [LocalReturn.lean](lean/LocalReturn.lean)
evaluates the recorded assignments in order and compares the final
binding with the generated RBS. A test covers the case where a name
is assigned twice and a first-write analysis would select the wrong
argument. Calls, branching assignment and other assignment forms
remain unresolved.

## Returning an argument array element

A fixed integer lookup on a positional argument can supply
Array[A] -> A? for that argument and the result. A straight sequence of
local bindings can carry an array or an indexed value into the return.
The rule records every array lookup in the sequence, including a
discarded lookup. It emits a signature only when all those lookups
refer to the same argument. Calls, ranges, computed indices and
nested lookups stay outside the rule.

The signature describes calls that use ordinary Array indexing.
An Array subclass can override the lookup and change the result.
The Ruby replay checks empty, short and long arrays, nil and false
elements, and identity for present values. [IndexedReturn.lean](lean/IndexedReturn.lean)
checks how the source selects an argument and models the nil result
on an empty array. The RBS certificate checks the array parameter
and nullable result independently of the emitter.

### Returning several indexed elements

The same rule handles a nonempty array literal of indexed values.
It follows local aliases for both the source array and the selected
elements. For this subset, all selected values and any discarded
lookups refer to a single array argument. For example, reading
indices zero and two yields [A?, A?], even when both positions are
out of range. The tuple itself is present.

The replay varies the input length around each index boundary and
compares the slots in source order. The certificate checks the
declared array argument and tuple width and requires an optional
element type at each position. Lean models the individual indices
and proves that reading a tuple preserves its length.

## Replaying dependencies without an application boot

The isolated dependency check loads selected entry points from the
verifier's bundle. The selected gems and their runtime dependencies
must have the versions recorded in the archive inventory. Replays resolve each active method to its installed file
and compare the digest with the archived source. The output records
the entry points, dependency versions and parent inventory digest.

For example, the parser version in an inventory can be exercised
using these entry points when they exist in the verifier's bundle.

```sh
bash verification/dependencies/isolated_dependency_check.sh "$inventory" tmp/parser-grammars parser \
  parser/ruby{18,19,20,21,22,23,24,25,26,27,30,31,32,33,34}
```

A JSON plan can select several gems. They load in the listed order,
and the observer attributes the active definitions after all entry
points have loaded.

An empty entry list selects a package for activation without requiring
a file from it. This supports metagems such as Rails. The plan must
still include at least one file in another entry list.

```json
{
  "ast": ["ast"],
  "racc": ["racc"],
  "parser": ["parser/ruby34"]
}
```

```sh
bash verification/dependencies/isolated_dependency_check.sh "$inventory" tmp/parser-dependencies --plan plan.json
```

The denominator includes all public source candidates in the selected
gems. The check exercises the replayable shapes recorded by the
inventory, including literal results, receiver and argument identity,
local bindings, array indexing, branches, tuples and records.
A return that depends on reading a live constant stays unresolved
in this check. It validates the
resulting RBS, checks callers in Steep and builds the corresponding
Lean certificates. A method whose entry point or override is missing
from the observations remains unresolved.

The isolated run writes `coverage.json` for the entire locked inventory,
including packages outside the replay plan. It records archive availability,
activation, dependency status, source candidates, replay outcomes and rejected
reasons. Its parameter counts distinguish constrained types, a shape with an
unconstrained component, `top`, and `untyped` in the emitted RBS. Native source
files are counted separately from Ruby method candidates. A Lean certificate
checks that the per-package counts account for every scanned candidate and
sum to the report.
Constructor and reader contracts also have per-package counts. Their
source unit is a class pattern. The report tracks accepted and unresolved
classes and totals the emitted constructor and reader entries with the
ordinary method declarations. Lean checks the two totals against their
respective source units.

The run also writes `entrypoint-suggestions.json`. It groups unmatched
methods by their archived Ruby file and ranks files by the number of
candidate definitions. Files already observed through Ruby's loaded
features or through the method snapshot are excluded, as are methods
already observed under the same owner and name. A suggested entry is a
file to try in another isolated replay. It can still require a different
boot order or additional dependencies.
Unresolved constructor patterns whose class was absent from the runtime
snapshot can also suggest an entry. Their archive file must be absent
from the loaded-file observations and the digest must match preflight.
One entry can carry both method and class candidates.

With an archive cache, `entrypoint-preflight.json` compares direct literal
loads in the suggested source with the verified archives, activated versions
and local Ruby standard library. It records absent providers, incompatible
platforms, version mismatches and unresolved load expressions. A candidate
with no known blocker can still fail on conditional or indirect loads.
For direct dependencies absent from the replay activation set, the same
report lists conventional Ruby entry candidates from verified archives.
It prefers the exact gem name, falls back to a unique underscore or
slash variant, and records missing, ambiguous and platform-incompatible
cases. Literal requirements are measured against the current activation
set. Adding a root can activate dependencies that were initially absent.

### Replaying a locked archive closure

Pass an archive cache before the plan to prepare the selected
dependency closure from the inventory.

```sh
bash verification/dependencies/isolated_dependency_check.sh "$inventory" tmp/archive-checked \
  --archive "$cache" --plan plan.json
```

The preparer verifies each archive digest, validates dependency
requirements against the locked versions and orders activation from
dependencies to dependents. It reuses installed matching packages
when available and installs missing packages from the cache into a
temporary gem home. Native extensions can require the Ruby headers
and a compiler. The runtime must match the selected archive
platform. Use the locked archive for that platform when building
the inventory.
If the cache contains several locked variants, the inventory selects a
unique host-compatible candidate and verifies its locked checksum. Cases
with several compatible candidates require a cache with an explicit
variant choice.

When `BUNDLED WITH` names a version with an archive checksum, the
inventory records that Bundler package as toolchain metadata. Bundler
can then satisfy a gem's runtime dependency through the same archive
verification path. The report keeps the toolchain package visible
alongside direct and transitive dependencies.

A fresh Ruby process activates the pinned packages before loading
the replay code. The report includes the activation source and
archive digest for each pinned dependency and the versions of the
replay tools. The RBS assembler, caller checks and certificates run
in the verifier's bundle.

The isolated observer also considers pinned transitive gems that load
a Ruby file while the explicit entries run. It records those new
files and distinguishes them from the verifier's already-loaded
files and from activation alone. The usual source and dispatch checks
apply to every inferred declaration from those gems.

For the packaged SQLite extension, a small set of native methods has
contracts backed by exact C registration and return bodies. Replay
checks the loaded Ruby ABI binary against the archive digest, verifies
native ownership and arity, and runs the methods against an in-memory
database. Lean checks the recorded integer and boolean results against
the emitted RBS. The correspondence between the archived C source and
its binary relies on the gem release.

`SQLite3::Statement#step` is checked against the complete archived C
body for the row-and-exhaustion contract. A row can contain integers,
floats, text or blob strings, and `nil` for SQL NULL. Exhaustion returns
`nil` for the whole row. The replay also checks a 64-bit row ID, the
change count, and statement column and parameter counts.

The binding contract covers integer indexes and string or symbol
parameter names. It supports integers, floats, strings and `nil` as
values. The replay checks round trips for those cases, rejection of an
unknown parameter and a boolean value, clearing bindings, and receiver
identity across binding, reset and clear. Parameter existence depends
on the prepared SQL. Additional implicit index coercions remain open.

The Ruby wrapper `Database#prepare` returns an open statement when
called without a block. With a block it yields the statement and
returns the block's result type. Replay checks that the wrapper closes
the statement after a normal return and after an exception.

SQLite's result builders choose an array cursor or a hash cursor using
`results_as_hash`. The common `ResultSet#next` contract admits both
shapes. `HashResultSet#next` retains its narrower hash result. Both
include `nil` at exhaustion, and hash rows can contain `nil` values.
Replay checks the alias, active Ruby methods and the matching native
statement before the cursor signatures enter the dependency bundle.

Prism's pinned C extension supplies parser entry points and Ruby result
types. The replay checks both a successful parse and syntax recovery
that still returns a program node. The signatures cover string input,
file path and starting line. Lean records the distinction between a
returned tree and a successful parse, and checks the complementary
success and failure predicates.

Prism's packaged `config.yml` supplies the generated AST field shapes.
The replay checks the pinned C bridge and Ruby sources, confirms every
getter against the active reflection table, and checks values from
successful and recovered parses. Child fields use the common
`Prism::Node` type, which also admits recovery nodes. Lean checks the
schema-to-RBS type mapping for each emitted getter. Steep checks typed
callers, including a caller that must handle a missing call receiver.

The isolated replay also checks stored constructor arguments from the
selected gems against their active Ruby definitions. The runner emits
`sig/dependency_storage.rbs`, keeps accepted and rejected candidates in
`sig/dependency_storage.json`, and validates the generic readers with
Steep and Lean alongside the ordinary reader signatures.

## Active Record transactions

The portable checker verifies class and instance transaction forwarding,
adapter dispatch, and the public transaction handle from the locked
Active Record sources. The fixture bundle replays commit, rollback,
and exceptions using an in-memory SQLite database. A normal block result
such as `false` can commit a write. `ActiveRecord::Rollback` returns
`nil` in both joined and savepoint transactions, while a joined rollback
can leave the write in the enclosing transaction for it to commit.

The signatures preserve the block result type and admit `nil`.
The public `closed?` can return `nil` while open, `true` for the null
transaction, or a state symbol. The replay checks the open, committed,
rolled back, and nonjoinable handles. Lean and Steep reject the claim
that `closed?` is always boolean. Isolation options and other database
adapters are outside the replay.

## GlobalID for records

The checker uses the locked GlobalID, URI, and Base64 archives. A
synthetic Rails application runs the GlobalID Railtie and creates test
records in SQLite, including a composite key with an escaped slash.
The replay checks the default and explicit app names, round trips from
both URI and URL-safe parameter strings, missing IDs, and parse failures.

The signatures give the ordinary identification mixin to Active Record.
On successful creation the parameter is a string. Parsing can return
`nil`, and the decoded model ID can be a string or an array of strings.
Lean computes the encoded parameters seen in the replay and proves that
its encoder emits no padding. Signed Global IDs, custom locators, and
arbitrary option hashes are outside this contract.

## Test assertions for matches and collections

The portable checker replays the locked Minitest archive in an isolated
process with the corresponding Rails test case. It verifies the Rails
alias for `assert_no_match` and tests matching and nonmatching strings,
empty and nonempty collections, and membership. The match assertion
returns `MatchData` on success for a string or regular expression
pattern. String patterns are escaped before matching.

The membership declaration requires an `include?` method that accepts
the element type. The empty assertion accepts any test subject and
reports a failed assertion for a subject without `empty?`. The replay
checks failure as well as normal results. Lean checks that the emitted
result type agrees with the replay, and Steep rejects an incorrect
result type and a non-pattern argument.

### Action Cable broadcasts

The portable checker replays Action Cable's test helper on a private test
adapter with the locked Minitest version. It verifies the count of
messages already on a stream and the count sent during a block,
including a block that sends to a different stream. The block form
restores the earlier messages and then appends the newly captured
messages. Payload matching uses Action Cable's JSON normalization.

The signatures are available to `ActionCable::TestCase`. For a pinned
Turbo Rails test hook, the checker also records its inclusion of the
helper in `ActiveSupport::TestCase`. The replay exercises the archived
Turbo helper inclusion on a synthetic test class. Application suites
are checked under normal Rails test loading with Active Job present.
Lean distinguishes total count from block count, and Steep checks
the stream, count, optional block, and successful result.

## Integer duration helpers

The portable checker reads the locked Active Support numeric extension,
duration arithmetic and time sources. The fixture bundle checks the active
definitions and replays `minute`, `minutes`, `hour`, and `hours`.
It checks elapsed seconds and the two `Duration#ago` result classes,
with both explicit references and the default `Time.current` with
and without a configured zone.

The generated signatures cover integer quantities and plain or zoned time
references. Lean checks the observed unit conversions and result cases.
Steep checks callers with both reference types and rejects a string
reference and an incorrect result type. The scope leaves calendar dates,
other duration units, and custom time-like objects unresolved.

## Parameters in controllers

The parameterized stage recognizes conventional controller ancestors
and checks the locked Action Pack source for the params reader,
strong parameter methods and permitted scalar table. It checks the
Active Support source for presence. The emitted signatures model
raw parameter reads separately from a single-symbol expect call.
Raw request values may include an array or parameter mapping. Expect
filters to a scalar and raises for a missing or blank value, while
retaining false.

The runtime replay checks the scalar table against Rails and
confirms the wrapping of hashes and nested array values.
[Parameters.lean](lean/Parameters.lean) proves that a successful modeled
expect call returns a scalar other than nil. The certificate reads
back the scalar alternatives and the expect signature. The rule
assumes standard HTTP values and ordinary Rails dispatch, including
the standard strong parameter implementation.

## Named route helpers

The routed stage reads a literal subset of the routing DSL as data
and replays it in a fresh route set. It supports a root route, named
static GET routes, and resources with simple singularization, explicit
actions, member POST routes and nested singleton resources. The replay
checks the locked Action Pack routing sources against the installed
version. It observes required path keys and the optional format
segment and exercises positional and named path arguments, `format`,
`anchor`, missing arguments and a parameter with a nil `to_param`.

[Routes.lean](lean/Routes.lean) models the route names, required path keys
and allowed call shapes. The certificate compares the model with the
Rails observations and checks the overloads parsed from the emitted
RBS. Ordinary positional format arguments are modeled when the path
has a format segment. For a root route, Rails ignores an extra
positional format argument and treats keyword `format` as a query
parameter. The contract accepts the keyword form. Query keys are added only when
they appear as string literals in recognized call sites and the replay
can round-trip the key and its escaped values without changing the path.
A required path key or a reserved Rails option cannot become a query
key through this rule. Mixed positional and named path parameters,
non-string query values and app-specific route changes remain outside
the model. The controller types assume
standard helper inclusion and dispatch.

Run `bundle exec ruby ../../../verification/web/route_query_cases.rb` from
`test/fixture/shop` to replay the query, required path key and reserved
option cases.

## Integration test contracts

The integrated stage uses the locked Action Pack, Rack, Rack Test and
Rails DOM Testing sources to recover request and assertion methods for
standard `ActionDispatch::IntegrationTest` subclasses. The signatures
cover GET and POST with ordinary request parameters, numeric and symbolic
response assertions, and CSS selectors with common comparison arguments.
When the app's routes are available, the same named path signatures are
included on the integration test class.

The selector result is nullable. A regular empty selection returns an
empty Nokogiri node set. The special assertion that the document has no
body returns nil when asked for a count of zero.
[Integration.lean](lean/Integration.lean) models those return paths and
checks the alternatives from the emitted RBS.

To reproduce the runtime observations in a fresh process, use the
lockfile, the archive cache for the current platform and the inventory
from a portable run.

```sh
bash verification/testing/integration_check.sh "$app/Gemfile.lock" "$cache" \
  "$output/gems.json" "$output/integration-observations.json"
```

The replay activates the locked dependency closure and exercises a
small in-memory Rack app with route helpers. It verifies status returns,
response assertions, the selector result and block argument, and
rejected calls. The modeled request values exclude arbitrary Rack
environments and multipart uploads. Selector substitutions and the
full Nokogiri node-set API remain unresolved.

## Request cookies and cookie jars

The cookie stage checks the locked Action Pack and Rack sources, then
replays cookie access with the verifier's fixture. It keeps the parsed
request header separate from the mutable cookie jar. Rack's header
parser can produce nil for an entry without an equals sign. The parsed
header therefore has string keys and nullable string values under the
standard Rack cookie cache assumption.

A mutable jar can store an integer and return it directly within the
same request. A later request sees the corresponding string from the
header. Signed and encrypted jars can return decoded non-string
values, and invalid values can return nil. The generated types identify
each jar in the chain. Reads from those jars use `top` until a
serializer and the relevant writes are established. In Steep, a
caller must refine those values before using them as strings.

[Cookie.lean](lean/Cookie.lean) models parsed header values and values after
a write. The certificate checks the generated declarations and the
observed types. The replay exercises a signed false, a signed integer,
an encrypted array and invalid cookies using the fixture configuration.

## String issuers for signed cookies

The writer audit recognizes a literal signed-cookie key that a controller
reads and fills on a blank value with `SecureRandom.hex`. It records the
reader and writer locations and counts the direct writes in the
application sources. Dynamic cookie keys, a jar that leaves this
recognized access pattern and an additional writer prevent a
single-writer result.

The formatter signature comes from the locked `securerandom` gem and the
running Ruby's `Random::Formatter` source. The replay checks the active
method and observes representative hexadecimal lengths.
[CookieWriter.lean](lean/CookieWriter.lean) proves that the hexadecimal model
produces two digits per byte and that the modeled issuer returns a
string when the cached value is absent or a string. The same replay
preserves a previously signed integer that the blank-value guard
accepts. The per-key string result stays conditional on the report's
history and dispatch assumptions, while the ordinary RBS captures the
formatter's string result.

## Redirect returns and assertions

The redirect stage models ordinary string targets and integer or symbol
status options. A normal `redirect_to` returns the status assigned to the
response. An already-performed response raises on a second redirect.
`assert_redirected_to` returns true after checking the status and
destination. Its default status check uses the 300 through 399 range.
An explicit status can also match a response outside that range.

[Redirect.lean](lean/Redirect.lean) models status assignment and the default
and explicit assertion checks. The replay exercises the redirect
controller and integration assertions with a local in-memory endpoint.
It also runs with a notification subscriber to check the instrumented
return path. The report records which Minitest source ran and whether it
matches the locked assertion source. To replay with the full locked
closure, prepare an activation file as in the archive replay section
using the `actionpack`, `rack-test` and `minitest` roots, then run
`ruby verification/web/redirect_replay.rb "$output/redirect_plan.json" "$state/activation.tsv"`.

## Controller response blocks

The controller response stage checks the locked Action Pack sources for
`head` and `respond_to`. The replay builds an empty response with
`head :no_content` and observes a Ruby return of true and an HTTP
status of 204. For a recognized Turbo MIME registration it also replays
a two-format wrapper. The HTML block returns a redirect status and the
Turbo Stream block returns true.

The rule accepts distinct, explicitly registered formats with zero-argument
response blocks whose return values are known. The generated RBS preserves
the wrapper's visibility. The checker's copy of the source uses a
return-type assertion for the `respond_to` expression. The original
application is read only. Variant blocks, implicit responses, unrecognized
formats and arbitrary block bodies stay unresolved.

[ControllerResponse.lean](lean/ControllerResponse.lean) proves that a selected
return kind comes from a registered arm. Its generated certificate checks
that the wrapper's union includes every modeled arm. Runtime replay also
covers an unsupported format, a registration without a block and the
first block winning when a format is registered twice.

## Results of model reader expressions

The checker follows already typed, zero-argument readers through a
single expression in an ordinary model method. It recognizes Active
Support's `present?` on the observed scalar and temporal types, and
`String#split` with a nonempty literal separator. It records the
source location and receiver types behind each signature.

The signatures describe normal returns. A nullable reader followed by
`split` still fails on `nil`, and the checker preserves the diagnostic
in the method body. Ruby replays the primitive operations without
loading the target models. Lean checks the result shapes and Steep
rejects callers that expect a different result.

The checker also recognizes the conditional form that returns `nil`
when an integer reader is `nil`, then takes the maximum of a
subtraction result and a literal floor. The normal result is an integer
or `nil`. The guard cannot establish that a second operand is present
or that rereading the first operand returns the same value. The replay
exercises both failure paths, and Lean proves that the successful
arithmetic respects the selected floor.

## Model queries and association methods

The model query stage derives a record of accepted field names from the
schema-backed columns and recognized `belongs_to` declarations. It uses
that record to type ordinary hash-form `where` and `create!` calls.
Query values may include arrays of the corresponding field type.
A zero-argument `where` yields a `where.not` receiver. Filtering,
negating, ordering and limiting retain the model.
The query interface retains the model through filtering and exposes
`exists?` and `destroy_all`. Constructor signatures cover a single
record and an array of attributes, including ordinary has-many
collections. Recognized association declarations keep their literal
name and options. Simple scope lambdas use the target model's query
interface as their receiver.

The replay uses temporary SQLite tables and the locked Active Record
implementation. It verifies a query comparing an associated record,
single and batch construction, and normal and aborted destruction.
A creation that rolls back can still return an unpersisted model.
A relation's `destroy_all` can still return a record whose callback
cancelled the deletion. The signatures describe the returned values.
They make no persistence claim.

For a locked implementation of `primary_abstract_class`, the replay checks
that registering an abstract application root returns the receiver class,
that repeating the call on that class succeeds, and that a different class
raises while the original registration survives. The generated class
method preserves the nominal receiver type on normal completion.

For the locked `Relation#each` delegation, iteration yields the relation's
record type. On normal block completion it returns the records array.
Without a block it returns an enumerator with the same element and result
types. Replay checks a relation, an association collection, an empty
relation, and rejection of an extra positional argument.

For conventional SQLite datetime columns, readers preserve `Time`,
`ActiveSupport::TimeWithZone`, and `nil` as possible results. Replay checks
both Rails timezone settings, NULL on reload, a required field before it
has been assigned, and epoch seconds in both modes. This contract relies
on standard codecs and supported writes to the datetime fields.

Literal `validates` declarations on known string columns can carry
contracts for built-in presence, maximum length, regular-expression
format and uniqueness options. Replay checks a valid row and each
rejection. The signatures check declaration arguments, and attribute
readers keep their schema types. Uniqueness reflects the validation-time
query.

A zero-argument class factory can return the local bound to its
model's `create!` call after creating a known child association. The
contract covers its normal return. An association write that raises
can still leave a partially persisted record.

Nested maps over literal integer ranges can build a string from sampled
letters and joins. Sampling requires a known nonempty source array.
Ruby replay checks ordinary sampling and the empty-array cases, and
Lean checks the inferred expression tree before the result enters the RBS.

[ModelQuery.lean](lean/ModelQuery.lean) models the nominal record type across
filtering and the result shape for single and batch construction. The
certificate checks the schema-derived fields and return types parsed
back from the RBS. Custom SQL, arbitrary scope expressions and
associations with unsupported options remain unresolved.

### Ordered finders

The checker builds model-specific `order` signatures from known columns
and the `:asc` and `:desc` directions. Ordering a model, relation, or
supported association preserves the model in the result. The SQLite
replay checks both directions, existing association order, and the
already-loaded and limited relation paths.

`last` returns a record or `nil` when called without a count. With an
integer count it returns an array of records in relation order, including
an empty array for zero or an empty relation. Lean checks these result
shapes on the ordered rows. Steep rejects an unknown column, an invalid
direction, and a call that assumes a record exists. Custom SQL orders
and adapter-specific expressions are outside this signature.

### Enum fields and selected query results

Literal string-backed and integer-backed enums provide nullable unions
of decoded labels for readers and `pluck`. Integer-backed declarations
can use a positional array of labels or an explicit map. Assignments and
creation use declared labels and known storage codes. Query filters
also admit raw strings, symbols and integer codes for integer-backed
columns. An unrecognized stored value can be selected while decoding
to nil.

Shared storage codes preserve the assigned label before a reload and
decode to the first registered label after a reload. The reader and
loaded-collection `pluck` signatures retain every declared label. Mixed
storage types, repeated labels and custom decoders remain unresolved.

The query interface also covers single-column `pluck` for recognized
columns, `first!` on an ungrouped model relation and `includes` for a
recognized association. Collection `pluck` allows nil for unsaved
records in a loaded association. [Enum.lean](lean/Enum.lean) proves that
every decoded result is a declared label or nil and that the first
matching code determines the decoded label. The certificate checks the
canonical label for each storage code and the emitted enum declaration.

### Nominal identifier codecs

The identifier stage recognizes the replayed `TypedId` codec by source
digest and connects literal `attribute` declarations to their
`Class.new(TypedId)` subclasses. Database integer columns retain their
nominal model identifier type in reads and `pluck`. Creation and
query filters also allow the plain integer and string inputs accepted
by the codec. A tagged identifier from a different model is excluded.

The replay uses in-memory SQLite and checks scalar casts, typed query
results and both direct and query-time rejection of another model's ID.
Association ID arrays retain nil because a loaded collection can hold
an unsaved record. [TypedIdentifier.lean](lean/TypedIdentifier.lean) models
the tag check, serialization and nullable decoding. Its certificate
checks the declared brand through the reader, query record and finder
signatures. Arbitrary custom codecs and nonconventional association
keys remain unresolved.

### Money attributes and aggregates

The money rule recognizes the replayed integer-cent codec by source
digest. Literal `attribute ..., Money::Type.new` declarations then
supply nullable money readers and inputs that accept either money
values or integer cents. The same contract applies to query fields and
single-column `pluck`.

An ungrouped SQL `sum` substitutes zero for a missing result before
decoding. It returns a money value even when there are no matches.
An explicit `.none` relation bypasses that operation and returns the
integer zero. These branches give the portable `sum` its
`Money | 0` return type. Empty `minimum` and `maximum` return nil.
[MoneyAggregate.lean](lean/MoneyAggregate.lean) models both sum branches,
the nullable extremes, and addition on integer-cent amounts. Grouped
aggregate results and block-form sums are outside this rule.

### Named association extensions

The association rule recognizes a local module used as a literal
`extend:` option on an ordinary `has_many`. The module must add
zero-argument methods that return simple literals. Names already used
by the Active Record relation or collection proxy are excluded.

The generated collection type keeps the target model's existing
methods and the extension's methods. In ordinary relation dispatch,
`where`, `where.not`, `order`, `limit` and `includes` keep the
extension on the returned relation. The replay checks those steps and
also checks an independent model query and array conversion.
[AssociationExtension.lean](lean/AssociationExtension.lean) models attachment
and retention. The certificate verifies the specialized RBS results
and checks that creation and projection retain their original types.

Literal `through:` and `as:` declarations can be checked as macro calls
while their readers remain unresolved. Alternate current scopes,
overriding extension methods and dynamic module expressions remain
outside this rule.

### Named scopes and anonymous extensions

The named scope rule recognizes zero-argument lambdas with literal
nil conditions in `where` or `where.not`. It also recognizes
declaration blocks that define zero-argument ordering methods over
known columns. The generated relation keeps the named-scope methods
through ordinary query steps. A checker annotation connects the
anonymous declaration block to a synthetic module so its body is
still type checked.

[NamedScope.lean](lean/NamedScope.lean) models the selected relation, the
fallback for a nil scope body and the addition of scope methods.
The replay also compares filtered results with an independent
relation. The RBS certificate checks the generated scope reader,
query results and ordering-method return. Dynamically computed scope
bodies and extensions with arbitrary method bodies remain unresolved.

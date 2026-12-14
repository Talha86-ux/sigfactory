# Method returns

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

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

## Returning an argument

Run the same shop check with a new output directory. The second command
uses Lean 4.36.0. Neither command changes the app signatures.

```sh
bash verification/shop/shop_check.sh "$cache" tmp/shop-projections
bash verification/shop/projections.sh tmp/shop-projections
bundle exec ruby verification/returns/projection_test.rb
```

[Inference](readers.rb) admits a single local read, including an explicit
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

[The conformance](projection_conformance.rb) reads the installed source again at the
live method location and checks the formal parameter names. It binds
the direct implementation to the class, an allocated instance, or an
object for a module method. Each of nil, false, an integer, a string
and an object must come back with the same identity. The runtime report
keeps successful conformances even when an override or private constant blocks
the signature. For example, a direct call to FunctionalVisitor#terminal
returns its second argument, but a descendant has an unresolved override.

[Projection.lean](../lean/Projection.lean) proves the check equivalent to matching
arity, valid indices and preservation of every possible membership predicate.
If two positions differ, distinct argument indices witness the error.
[The certificate writer](projection_certificates.rb) parses the emitted
RBS again, extracts its arity and type variable position and pairs them
with the independent conformance data. Each theorem in Certificates.lean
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
and app/Stored.lean. [Constructors](constructors.rb) looks for a plain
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

[The conformance](constructor_conformance.rb) checks live owners and source locations,
the absence of an ordinary writer, and the observed subclass readers.
All 15 explicit values preserved identity. A reflective write and a singleton
override each broke the claim on every class. The scanner cannot exclude
arbitrary metaprogramming or changes after boot.

[Constructor.lean](../lean/Constructor.lean) proves preservation across any sequence
of modeled writes to other fields while the reader stays unchanged.
The three generated proofs compare the stored position with the type
variable in each reparsed constructor declaration. The Ruby adapter checks
the private initializer, the reader and the default overload. Parsing,
field identification and the translation to slots are trusted. Swapping
both constructor signatures in a two-slot example failed the Lean check.

[Constructor callers](constructor_callers.rb) tests all three interfaces
together with the gem signatures. Six positive cases and seven negative
cases matched expectations, including a call through Rack, Mail and TypedId.

## Branch-dependent gem declarations

[Guarded extraction](guarded.rb) scans the same 2,630 library files in
all 66 archives during the ordinary inventory pass. It follows named
classes and modules, singleton class bodies and nested if, unless and
case branches. It records lexical guards and source locations without
evaluating predicates. It skips dynamic module bodies, methods nested
inside methods and definitions with arbitrary receivers.

[Selection](guard_selection.rb) requires a single active public observation,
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

[Guard](../lean/Guard.lean) proves the eligibility decision and uniqueness of
the matched stamp. [The certificate generator](guard_certificates.rb)
checks each of the 305 decisions using tokens for digests and parameter
lists. Ruby supplies the method keys, line uniqueness, grouped observations
and ordinary inventory. Neither Lean nor the scanner predicts which
predicate a future application will take.

## Dynamic methods in the shop

[A separate boot](../shop/dynamic_trace.rb) records calls to Active Support's
delegation and callback generators. It matches a live method back to
the reference observation by owner, visibility, source location, digest
and parameters. [The audit](delegates.rb) checks file digests against
the locked archives. See `dynamic_trace.json` for each wrapper, target
or override, and `delegates.json` for the positional decisions.

| Runtime-only keys after branch selection | 2,450 |
| --- | ---: |
| Delegates examined on Order or Customer#orders | 256 |
| Callback methods linked to a definition event | 160 |
| Other origins still to investigate | 2,034 |

The 160 include 26 aliases. Installing a callback can redirect the
runner to the bang method, even on a descendant. The conformance first
observes a block result and nil without a block. After installing a
before callback that throws `:abort`, the same receiver returns false
without yielding. A trace describes the callback state at observation time.

On Order, find, find_by and find_by! have overriding implementations.
Of 253 remaining targets, 13 have keywords outside this experiment.
For 213 open forwarders and 27 single-argument setters, [Lean](../lean/Delegates.lean)
checks inclusion through both positional parameter lists. For 140 of
these 240 pairs, the wrapper alone accepts more argument counts.
[Certificates](delegate_certificates.rb) check the smallest rejected
count for each such pair and compatibility for the rest.

Seven checked calls fail with the predicted arity error, including
limit with zero arguments and first with two. Two more calls to reorder
with no arguments fail inside the body despite passing both binders.
The model assumes unchanged forwarding and stable dispatch on the
sampled receiver. It cannot determine argument values, return types or
body preconditions. No new RBS is emitted from this evidence alone.

## A guard inside the delegated body

[QueryBodies](../queries/query_bodies.rb) matches the active source line and original
method name against the archived QueryMethods file. It looks for a named
rest parameter, a leading argument check, a final call on spawn and a
unique bang definition ending in self. The check happens before blank
elements are removed. The [shop conformance](../queries/query_conformance.rb) exercises
32 paths on Order and Customer#orders, including the left_joins alias.
All reject zero arguments. Order.reorder(nil) succeeds.

For five column methods and six association methods on each receiver,
the conformance supplies each candidate symbol separately and loads the SQL
result. It checks the guard and bang calls and the identity of the
returned relation. An absent association passed to joins can survive
construction and fail on load. The other ten paths retain a reason for
missing argument evidence. See `query_bodies.json` and `query_conformance.json`.

[QueryContracts](../queries/query_contracts.rb) emits 22 partial declarations in
`queries.rbs`. The shop adapter adds the proxy interface in
`query_scopes.rbs`. The [consumer test](../queries/query_callers.rb) accepts all
126 single-symbol cases and rejects 66 mutations. The 36-file diagnostic
set is unchanged. These contracts describe a finite subset of valid
calls. They omit other valid forms including multiple arguments, nil,
hashes and SQL expressions. They assume the same schema, dispatch,
SQLite configuration and model associations. A relation result alone
does not certify the selected attributes or the effect of grouping.

[QueryBody](../lean/QueryBody.lean) models the guard before normalization,
preservation of the model on a successful bang operation, and failure
after the guard. [Certificates](../queries/query_certificates.rb) reparse each RBS
argument union and check that every emitted symbol has a conformance on the
corresponding receiver. They assume Ruby supplies truthful observations.
The body recognizer is syntactic. Lean does not verify arbitrary Ruby
control flow, clone semantics, SQL validity or future query success.

## Required arguments with a literal result

The inventory also recognizes methods with required positional arguments
whose body returns one literal or executes a bare return. The generated
signature promises the written number of arguments using top for each
ignored value. The return type comes from the literal. The optional
argument extension below covers literal defaults. Keywords,
destructuring and effectful expressions stay outside this rule. A runtime override with a different arity blocks emission even
when its result would fit the same boolean type.

The shop runtime check reopens the installed source at the matched
method location and conformances the direct method with five classes of
inputs, plus calls with too many and too few arguments. Steep checks
each emitted method against calls with matching and mismatched arity
and result use. [LiteralMethod.lean](../lean/LiteralMethod.lean) proves the
result is unchanged when the argument count stays fixed and checks
whether a literal result fits the declared type. The certificate
compares the live observations with the emitted RBS. Source
attribution and the absence of later dispatch changes remain
assumptions.

## Returning the receiver

The inventory recognizes a direct self expression or an explicit
return self. It retains the declared positional arity and emits the
RBS self type. Runtime conformance checks object identity using the bound
implementation. For classes with disabled allocators it uses core
singleton values or existing instances. A missing conformance receiver
leaves the signature unresolved.

[ReturningSelf.lean](../lean/ReturningSelf.lean) models a direct receiver
return and shows that returning a fixed object fails for a distinct
receiver. The CRuby and Steep tests cover an inherited instance
method, an inherited class method and chaining into methods on the
subclass. The generated certificates check the declared arity and
self return against the conformance evidence. They rely on the installed
source and on observed dispatch continuing to hold after boot.

## Empty method bodies

A method with no body returns nil when execution reaches the empty
body. The inventory recognizes this shape for zero arguments and for
required positional arguments. The same analysis extends to literal
optional arguments as described below. At runtime, conformance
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
unresolved. Runtime conformance checks every accepted arity and rejects one
above the maximum and one below the minimum when that count exists.
The Steep probes check both full and omitted arguments.

The literal certificates read the required and optional parameter
lists back from RBS and compare the resulting arity range with the
conformance evidence. Lean checks the result contract across the range and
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

The Ruby conformance covers the required keys alone, all keys and each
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
the archive locations and conformances identity with five different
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
remain unresolved. The conformance varies one slot at a time and checks
all inferred readers against the corresponding objects.

The generated Lean certificate extracts the type variable on each
reader, maps it through the class and constructor types, and compares
the resulting position with the source observation. This also rejects
an accidental swap of two readers whose types are individually valid.

### Explicit readers and unrelated initial values

A public parameterless method that reads one instance variable can
serve as a reader even when its name differs from the variable name.
The signature keeps the method name. The evidence records the field
and constructor slot separately, and the conformance checks for writers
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

The shop conformance varies the guard values and checks the result
against the selected leaf. A conformance that would need to modify live
class state stays unresolved. The dispatch check accepts a narrower
literal return from an override when the parameter shapes still
match. [BranchReturn.lean](../lean/BranchReturn.lean) proves that every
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

The shop conformance checks the installed method, varies one argument at
a time and checks identity for the projected values. It also checks
array length and that repeated calls return distinct arrays. The
Steep probes use the declared tuple and reject a wrong result type.
[DependencyTuple.lean](../lean/DependencyTuple.lean) proves that the model
preserves the tuple when the recorded slots and literal classes
match the generated RBS. A swapped slot supplies a counterexample.

## Returning hashes with fixed keys

A hash literal with distinct symbol keys can supply a record type
when its values are scalar literals or direct reads of required
positional arguments. This includes shorthand values such as id:.
The report preserves the source locations and the argument slots.
Key order is irrelevant to the RBS contract. Duplicate keys, computed
keys and splats stay outside this rule.

The Ruby conformance checks the exact key set and the identity of values
derived from arguments. The report records a separate conformance and
certificate for each emitted record. [DependencyRecord.lean](../lean/DependencyRecord.lean)
checks that the declared keys and values agree with the checked
shape and rejects duplicate keys and renamed keys.

## Returning a local binding

A sequence of direct local assignments can preserve the origin of a
returned value. The initial bindings are the positional parameters.
Each assignment copies a local binding or stores a scalar literal.
A later assignment to a name replaces that name's binding without
changing previously copied values. The inventory records the
assignments and the returned name alongside their source locations.

The conformance checks positional identity or the literal return type
against the installed method. [LocalReturn.lean](../lean/LocalReturn.lean)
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
The Ruby conformance checks empty, short and long arrays, nil and false
elements, and identity for present values. [IndexedReturn.lean](../lean/IndexedReturn.lean)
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

The conformance varies the input length around each index boundary and
compares the slots in source order. The certificate checks the
declared array argument and tuple width and requires an optional
element type at each position. Lean models the individual indices
and proves that reading a tuple preserves its length.

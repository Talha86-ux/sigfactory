# The shop fixture

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Static callers and the booted shop

Install the root and shop bundles from their lockfiles. From the repository
root, with the absolute cache path from the previous section, run

```sh
bundle exec ruby verification/shop/shop.rb "$cache" > "$cache/shop.json"
bundle exec ruby verification/shop/static.rb "$cache/shop.json"
(cd test/fixture/shop && bundle exec ruby ../../../verification/shop/runtime.rb "$cache/shop.json") > "$cache/runtime.json"
```

The locked versions (Prism 1.9.0, RBS 4.2.0, Bundler 4.0.18) reproduced the
initial counts before extending inference. [Static callers](static.rb) uses Sigfactory's in-process
Steep 2.1.0 project with collection loading disabled and only the generated
Rack fragment. It accepts `Rack.release.upcase` and requires exact diagnostics
for an extra argument, an integer operation on the result and a misspelling.

[Runtime comparison](runtime.rb) boots Rails 8.1.4.1 with in-memory SQLite.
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
[Forwarding probes](../returns/forwarding.rb) check the keyword flag in all sixteen
methods at entry, using a positional hash with the same contents as a
control. A middleware with a required keyword also receives the value
through the full stack. The delegate accepts no arguments and rejects one.

[Forwarding.lean](../lean/Forwarding.lean) covers the ambiguity of a positional
rest with an anonymous keyword rest, without trailing or named keyword
parameters. Ruby can give identical parameter lists for a method tagged
with `ruby2_keywords` and one declaring `**`. A keyword-only call can fill
a required positional slot in the former. The model proves exactly when
the same call witnesses a shortage in both interpretations. The Hegel
test in `test/hegel/false_signatures_test.rb` builds both Ruby methods
and compares their dispatch with the diagnostic over 300 generated cases.
The models assume ordinary argument binding and exclude the method body.

## Measuring the whole shop

[Shop diagnostics](shop_diagnostics.rb) copies only the Ruby sources under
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

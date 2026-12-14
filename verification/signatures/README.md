# Signatures

Experiment notes for this directory. See [the verification index](../README.md) for the layout and [the plan](../PLAN.md) for the current priority.

## Checking positional calls

Run `bash verification/check.sh` from the project root with Lean 4.36.0
and Ruby 3.4 with RBS installed. The check uses Lean's standard library.
It runs independently of a Rails boot and the gem's runtime.

[Positionals.lean](../lean/Positionals.lean) defines a call by how many optional
and rest arguments it supplies in addition to the required arguments.
For one overload and one method, `correct` proves that the checker returns
no witness exactly when the method takes every permitted argument count.
`minimal` proves that a returned count is the smallest counterexample.
The proofs quantify over arbitrary natural numbers.

[Conformance.lean](../lean/Conformance.lean) enumerates 48 shapes on each side. Each group
of required, optional and trailing arguments ranges from zero to two,
with and without a rest parameter. Trailing arguments need an optional
or rest parameter. [conformance.rb](conformance.rb) builds ordinary Ruby methods
for both sides, compares dispatch with the witness, and checks the verdict
against `FalseSignatures.refusals` using the target's actual parameters.
The source shape is constructed directly. This tests the Ruby implementation
on a finite corpus and assumes the extraction of shapes is correct.

The model excludes keywords, blocks, argument values and restrictions
inside method bodies. The next case is a method that receives keywords
as a positional hash. Omitting an optional keyword can leave a required
positional slot empty. A conformance should distinguish that from a required
keyword and from a method declaring `**nil`.

## Candidates

A candidate is one method type that sigfactory did not make, such as a line of an RBS collection.
[The plan](../PLAN.md#a-candidate-signature) has the design: a candidate is a hint, and it reaches the generated signatures only when a conformance on the app's gems saw it hold.

[candidates.rb](candidates.rb) reads the candidates of the files a run names, and writes the ones that held.
[candidate_conformance.rb](candidate_conformance.rb) calls each method in the bundle it runs in and prints what it saw.
[candidates_test.rb](candidates_test.rb) runs both on an invented library, with a wrong candidate that is dropped; `bash verification/check.sh` runs it.

A pipeline run takes the files in `SIGFACTORY_CANDIDATES`, a file or a folder of `.rbs` files, with a colon between two:

```sh
SIGFACTORY_CANDIDATES=/path/to/hints \
  bash verification/application/portable_check.sh test/fixture/shop /path/to/cache /path/to/new-output
```

The run then leaves `candidate_plan.json` (each candidate, and each file with its SHA-256), `candidate_observations.json` (what the conformance saw), and `candidates.rbs` (the signatures of the last stage, when a candidate was written).
`portable.json` holds one record a candidate under `candidates`, and the stage `with_candidates` is the check with them.
`checked/` keeps that stage. The stages before it do not read the candidates.

The conformance calls the method, on a new receiver, in a new empty folder, with no app and no database. So name files whose methods read. It loads the frameworks the lock holds and no other gem, so a candidate of another gem is dropped as `unreached` today.

This repository holds no candidate file: a gem's signatures stay outside it.
On the shop's gems, a file with these three candidates gives one `observed` and two `contradicted`:

```rbs
module ActiveModel
  module Validations
    def errors: () -> Errors
  end
end
module ActionController
  class Metal
    def response: () -> ActionDispatch::Response
    def request: () -> ActionDispatch::Request
  end
end
```

`errors` gave an `ActiveModel::Errors` in each of 4 calls, and is written on `ActiveRecord::Base`. `response` and `request` gave nil on a controller outside a request, so both stay `untyped`.

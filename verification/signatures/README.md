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

[Replay.lean](../lean/Replay.lean) enumerates 48 shapes on each side. Each group
of required, optional and trailing arguments ranges from zero to two,
with and without a rest parameter. Trailing arguments need an optional
or rest parameter. [replay.rb](replay.rb) builds ordinary Ruby methods
for both sides, compares dispatch with the witness, and checks the verdict
against `FalseSignatures.refusals` using the target's actual parameters.
The source shape is constructed directly. This tests the Ruby implementation
on a finite corpus and assumes the extraction of shapes is correct.

The model excludes keywords, blocks, argument values and restrictions
inside method bodies. The next case is a method that receives keywords
as a positional hash. Omitting an optional keyword can leave a required
positional slot empty. A replay should distinguish that from a required
keyword and from a method declaring `**nil`.

# The maximum of a nonempty tally

A private helper of a class that the object contract typed, whose input is an array of one scalar type: `return ... if items.empty?`, then `counts = items.tally`, then `winner, count = counts.max_by { |_key, n| n }`.
After the guard the counts hold at least one pair, so `max_by` gives a key of the input's element type and its Integer count, never nil.

## What it writes

It writes no signature.
It puts a type assertion, `#: [::String, ::Integer]` for an input of Strings, at the end of the `max_by` line of the checked file (`page.annotate`), and the checker of the stages after it reads that copy. The application's own file keeps its text.

- The input is `::Array[::String]`, `::Array[::Integer]`, or `::Array[::Symbol]`, as the object contract's rows give it.
- The helper's first statement is an `if` that only returns, on `input.empty?`. The second is `local = input.tally`.
- Between the tally and `max_by` it accepts an empty local array assignment and an early return whose condition only compares the size of the input or of the counts with an integer.
- `max_by` takes a block of two parameters that gives the second one, and its result goes to two locals.
- The line ends with the call: a line that already ends in other text, such as a comment, gets no note.

Its report, `facts`, lists each note with the guard, the tally, and the two locals, and `annotations` the notes themselves.

## What it stands on

It stands on no gem: the rule is about Ruby's own Array and Hash.
`tally_conformance.rb` runs the cases that `Tally.lean` prints on CRuby: an empty input, inputs with ties, the counts cleared after the tally, and an Array subclass whose `empty?` lies.

## Why it is right

`Tally.lean` models `tally` as a fold that adds each key and `max_by` as a fold over the pairs. `guarded_has_pair` proves that a nonempty input gives a pair, and `clearing_counterexample` shows that cleared counts give none, which is why the rule refuses a helper that touches the counts.

## What it assumes

- Ordinary Array, Hash and Enumerable dispatch with a homogeneous input.
- No external mutation between the guard and tally or on the fresh hash.

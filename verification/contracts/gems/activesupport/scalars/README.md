# Scalar returns

Three returns of plain values that the inherited overloads leave wider than a call gives: `String#blank?`, `String#[]` at offset zero with a literal length, and `Integer#clamp` with integer or nil bounds.

## What it writes

- `String#blank?` gives `bool`, where the part `blank` stands.
- For each literal length `N` from 0 to 2147483647 that the checked files use in a call `x[0, N]` with no block, `String#[]` gets the overload `(0, N) -> ::String`, with the inherited overloads after it (`| ...`). blank? and these overloads are in one `class ::String` block.
- `Integer#clamp` gets `(::Integer?, ::Integer?) -> ::Integer`, with the inherited overloads after it.

The signatures say what a normal return gives. `clamp` with an upper bound under its lower bound still raises.
A slice that does not start at zero, a length that is not a literal, and a clamp with a Float bound keep the inherited overloads.

Its report, `prefixes`, lists each call that gave a length, with its file and line.

## What it stands on

- The part `blank` stands on the marker lines of `String#blank?` in the locked Active Support: `empty? ||`, then `match?` of the blank pattern, or of the pattern for the string's encoding. The block of `stands_on` also reads the shape of the body, one `empty? || ...` that calls `match?` on each pattern, so a body of another shape leaves the part out. The method is on the reviewed list with its claim: it gives true or false.
- Where the part does not stand, the contract still writes the slices and `clamp`, which stand on no line of a gem.
- `scalars_conformance.rb` runs in the shop in the bundle the conformances share, with a table of its own in memory. Where the part stands, it checks that `blank?` is the one of the locked file and gives the answers the contract leans on, and it runs each case that `Scalars.lean` prints: slices of strings of one-byte, two-byte, four-byte, and space characters, `clamp` with integer and nil bounds, and a guard on an Active Record attribute that a conversion clears between two reads.
- The contract writes nothing when the conformance did not run or found other files loaded.

## Why it is right

`Scalars.lean` models `String#[]` with an offset and a length (`slice`), and `clamp`. `zero_offset` proves that a slice at zero gives the smaller of the size and the length, and `clamp_raises_iff` that clamp raises only when both bounds are given and the lower is greater.
`checkPrefixes` takes the lengths that the read of the files found and the overloads that the written RBS declares. It accepts when the overloads are those lengths, in order, each at offset zero with a nonnegative length and a String return. `prefixHolds_sound` proves that such an overload never gives nil, on a string of any size.

`certify` in `scalars.rb` asks `checkPrefixes` once for the run.
`scalars_certificate_test.rb` shows that Lean refuses an offset past zero, a negative length, a return that may be nil, and a length that the files do not use or that the RBS lost.

The guard cases show why a nullable attribute read twice is not narrowed: a call between the two reads can clear it. A local snapshot keeps the value.

## What it assumes

- Ordinary CRuby `String#[]` and `Integer#clamp`.
- The standard Active Support String extension is loaded.

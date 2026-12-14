# Parsed collections

The list of Floats that a helper makes with a numeric parser, and its least, greatest, and mean value.

## What it writes

No signature. For each parser that the numeric parser contract typed, where the helper compacts the parsed list into a local, it puts a type assertion for the checker at the end of the line in a copy of the checked file: `#: ::Array[::Float]` on the compacted list, and, when the next statement is `if list.size > N` with N at least 0, `#: ::Float` on each assignment at the start of that branch of `list.min`, `list.max`, or `list.sum / list.size`.

The stages after it check the copy with the notes. A line that ends in more than the statement, a comment too, takes no note. Its report, `collections`, lists each note with the line and what it is about.

## What it stands on

- No gem: the rule reads Ruby's own Array methods on Floats.
- The reports of the object contract and of the numeric parser contract.
- `numeric_parsers_conformance.rb` holds what the notes lean on: compact keeps an infinite Float, min, max, and the mean of a nonempty list of Floats are Floats, and an empty list has none.

## Why it is right

The notes follow from the parser's signature and the nonempty guard, which the parser contract certifies and its conformance runs. No Lean model is about the notes themselves, so the contract has no `certify`. `examples` shows that the compacted list of a parser's results is a list of Floats, and one of Strings is not.

## What it assumes

- Ordinary Array#compact, min, max, sum, and size on Floats.
- No write of the list between the guard and the reads.

A note makes no claim that a value is finite: a long decimal can overflow to infinity, and rounding infinity raises.

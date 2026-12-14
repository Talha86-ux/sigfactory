# Numeric parsers

A private method that turns one String into a Float or nil, called on each String of a list that a typed helper reads.

## What it writes

For each class that the object contract typed with a helper whose input is `::Array[::String]`, and each private method of the class that the helper maps the list through (`values = input.map { |x| parse(x) }.compact`), when the method is a parser: `def parse: (::String) -> ::Float?`, under `private`.

A parser has guards `return <Float literal> if input == "<String literal>"`, then `input.match?(/<pattern>/) ? input.to_f : nil`. A method of any other shape gets no signature.

Its report, `parsers`, lists each parser with its uses (the line, the column, and the name of the compacted collection) and its exits. The numeric and formatting contracts read it.

## What it stands on

- No gem: the rule reads Ruby's own String and Float methods.
- The report of the object contract: the helper and its typed input.
- `numeric_parsers_conformance.rb` runs a parser of this shape on CRuby, with no application: each case of `NumericParsers.lean`, then compact, min, max, and the mean of Floats, an infinite one too, and the rounding of infinity.

## Why it is right

`NumericParsers.lean` classifies a token as an alias, a decimal, a decimal that overflows to infinity, or an invalid text, and proves that a token gives no value exactly when it is invalid, and that compact drops the invalid ones and keeps infinity. The classification is a premise that the conformance checks on CRuby. `certify` checks that the written RBS types each parser as `(::String) -> ::Float?` and that its exits give a Float and nil, and states the theorem for it.

`examples` shows that a parser gives a Float or nil, and that a Float alone is refused.

## What it assumes

- Ordinary String comparison, match?, and to_f.
- The constructor input hypothesis applies to the private helper.

The RBS covers the class of the normal return values. It makes no claim about finiteness.

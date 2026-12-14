# Formatting

A private method that formats a parsed number for a message: `"from #{display(low)}"`, where `low` is the least of the floats that the numeric stage parsed.

## What it writes

- For each such method: `private def display: (::Float) -> ::String` in its class.
- A method is typed only when a string interpolation in the helper that the object stage read calls it with one local, that local is bound once, after the nonempty guard, to the least, the greatest, or the mean of the parsed floats, and each normal exit of the method gives a String. The exits are read from a small set of numeric expressions: `*` and `/` with a Float, `==`, `round`, `floor`, `to_i`, `to_s`, a local, a literal, and an `if` whose two branches have one type.
- The signature says what a normal return gives. It says nothing about an exception: rounding a nonfinite Float raises.

## What it stands on

- No gem: the rule reads Ruby's own numeric methods. The reports of the object stage (the helper that the constructor calls) and the numeric stage (the parsed floats and where they are used).
- `formatting_conformance.rb` runs each case that `Formatting.lean` prints through a formatter of this shape on CRuby: ties in both directions, a literal alias, and the inputs where rounding raises. It also shows that a finite Float can overflow when it is scaled.

## Why it is right

`Formatting.lean` models rounding to tenths over multiples of a quarter, which a Float holds exactly. `finite_returns` says that a finite input of that domain gives a String, and `finite_input_can_overflow` that a finite input can still raise. The model does not model all of floating point, and it has no checker of the rows that the contract writes. So the contract has no `certify` yet.

## What it assumes

- Ordinary CRuby numeric dispatch: no file of the application redefines the numeric methods that a formatter calls.
- The local bindings follow the nonempty guard.
- RBS describes normal returns. An operation may raise for a nonfinite operand or for an intermediate result.

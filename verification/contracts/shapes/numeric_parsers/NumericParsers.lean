import Std

namespace Sigfactory.NumericParsers

inductive Token where
  | alias | decimal | overflow | invalid
  deriving DecidableEq

inductive Magnitude where
  | finite | infinite
  deriving DecidableEq, Repr

-- Lexical classification is a premise. The model does not implement
-- CRuby's regexp engine or floating-point conversion.
def parse : Token → Option Magnitude
  | .alias | .decimal => some .finite
  | .overflow => some .infinite
  | .invalid => none

def compact (tokens : List Token) : List Magnitude :=
  tokens.filterMap parse

theorem invalid_is_absent (t : Token) : parse t = none ↔ t = .invalid := by
  cases t <;> simp [parse]

theorem compact_omits_invalid (rest : List Token) :
    compact (.invalid :: rest) = compact rest := rfl

theorem overflow_survives_compact : compact [.overflow] = [.infinite] := rfl

def label : Magnitude → String
  | .finite => "finite"
  | .infinite => "infinite"

end Sigfactory.NumericParsers

open Sigfactory.NumericParsers

def main : IO Unit := do
  for (name, token) in [
    ("word", Token.alias), ("int", .decimal), ("decimal", .decimal),
    ("long", .overflow), ("newline", .invalid), ("empty", .invalid),
    ("negative", .invalid), ("trailing", .invalid), ("exponent", .invalid)] do
    IO.println s!"{name} {((parse token).map label).getD "nil"}"

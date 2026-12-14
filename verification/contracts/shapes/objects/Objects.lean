import Std

namespace Sigfactory.Objects

inductive Tag where
  | string | integer | bool | nil | float | regexp | symbol
  deriving DecidableEq

-- Ruby parallel assignment takes the first values and fills missing
-- positions with nil. Remaining values have no corresponding reader.
def stored (arity : Nat) (returned : List Tag) : List Tag :=
  (List.range arity).map fun i => returned[i]?.getD .nil

theorem read_slot (arity : Nat) (returned : List Tag) (i : Nat) (h : i < arity) :
    (stored arity returned)[i]? = some (returned[i]?.getD .nil) := by
  simp [stored, h]

theorem checked_read (expected returned : List Tag) (i : Nat)
    (check : returned = expected) (h : i < expected.length) :
    (stored expected.length returned)[i]? = expected[i]? := by
  subst returned
  rw [read_slot _ _ _ h]
  simp [List.getElem?_eq_getElem h]

-- The checker of one reader on one exit of the helper. `exit` is what the
-- read of the helper found that exit returns, `helper` the tuple that the
-- written RBS declares the helper returns, and `declared` the type that
-- the written RBS gives the reader of the slot at `index`.
def checkReader (exit helper : List Tag) (index : Nat) (declared : Tag) : Bool :=
  exit == helper && (stored helper.length exit)[index]? == some declared

theorem checkReader_sound (exit helper : List Tag) (index : Nat) (declared : Tag)
    (h : checkReader exit helper index declared = true) :
    (stored helper.length exit)[index]? = some declared := by
  simp [checkReader] at h
  exact h.2

theorem short_counterexample :
    stored 3 [.string, .string] = [.string, .string, .nil] := by decide

def label : Tag → String
  | .string => "String"
  | .integer => "Integer"
  | .bool => "Bool"
  | .nil => "NilClass"
  | .float => "Float"
  | .regexp => "Regexp"
  | .symbol => "Symbol"

end Sigfactory.Objects

open Sigfactory.Objects

def main : IO Unit := do
  for (name, result) in [("short", [.string, .string]), ("normal", [.string, .string, .bool]),
                         ("extra", [.string, .string, .bool, .integer]), ("wrong", [.string, .integer, .bool])] do
    IO.println s!"{name} {String.intercalate " " ((stored 3 result).map label)}"

import Std

namespace Sigfactory.ObjectTuple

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

end Sigfactory.ObjectTuple

open Sigfactory.ObjectTuple

def main : IO Unit := do
  for (name, result) in [("short", [.string, .string]), ("normal", [.string, .string, .bool]),
                         ("extra", [.string, .string, .bool, .integer]), ("wrong", [.string, .integer, .bool])] do
    IO.println s!"{name} {String.intercalate " " ((stored 3 result).map label)}"

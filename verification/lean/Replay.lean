-- Emit a small deterministic corpus for comparison with CRuby.
import Positionals
open Sigfactory

def shapes : List Shape := Id.run do
  let mut result := #[]
  for required in [:3] do
    for optional in [:3] do
      for rest in [false, true] do
        for trailing in [:3] do
          if trailing == 0 || rest || optional > 0 then
            result := result.push (Shape.mk required optional rest trailing)
  return result.toList

def fields (s : Shape) : String :=
  s!"{s.required} {s.optional} {s.rest.toNat} {s.trailing}"

def main : IO Unit := do
  for s in shapes do
    for m in shapes do
      let result := ((witness s m).map toString).getD "-"
      IO.println s!"{fields s} {fields m} {result}"

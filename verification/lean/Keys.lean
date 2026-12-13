-- Key identity is independent of its stored payload. The parser fragment
-- below covers exactly three ASCII decimal digits with a leading zero.
import Std

namespace Sigfactory.Keys

structure Key (α : Type) where
  table : Nat
  payload : α

def accept (table : Nat) (key : Key α) : Option (Key α) :=
  if key.table = table then some key else none

theorem preserves (table : Nat) (key : Key α) :
    accept table key = some key ↔ key.table = table := by
  simp [accept]

theorem separates (table : Nat) (key : Key α) :
    accept table key = none ↔ key.table ≠ table := by
  simp [accept]

def decimal (a b : Fin 10) : Nat := 10 * a.val + b.val

def detected (a b : Fin 10) : Option Nat :=
  if a.val < 8 ∧ b.val < 8 then some (8 * a.val + b.val) else none

theorem agreement (a b : Fin 10) :
    detected a b = some (decimal a b) ↔ a.val = 0 ∧ b.val < 8 := by
  unfold detected decimal
  split <;> simp <;> omega

theorem invalid (a b : Fin 10) :
    detected a b = none ↔ 8 ≤ a.val ∨ 8 ≤ b.val := by
  unfold detected
  split <;> simp <;> omega

-- The smallest decimal value for which both parses succeed but differ.
theorem minimum (a b : Fin 10) (n : Nat) (ok : detected a b = some n)
    (diff : n ≠ decimal a b) : 10 ≤ decimal a b := by
  unfold detected at ok
  unfold decimal at *
  split at ok <;> simp at ok <;> omega

example : decimal 1 0 = 10 ∧ detected 1 0 = some 8 := by decide

end Sigfactory.Keys

open Sigfactory.Keys

def main : IO Unit := do
  for a in List.finRange 10 do
    for b in List.finRange 10 do
      let result := match detected a b with
        | some n => toString n
        | none => "error"
      IO.println s!"0{a.val}{b.val} {decimal a b} {result}"

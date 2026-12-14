import Std

namespace Sigfactory.Tally

def add (key : String) : List (String × Nat) → List (String × Nat)
  | [] => [(key, 1)]
  | (k, n) :: rest =>
      if key == k then (k, n + 1) :: rest else (k, n) :: add key rest

def tally (keys : List String) : List (String × Nat) :=
  keys.foldl (fun counts key => add key counts) []

def maximum (pairs : List (String × Nat)) : Option (String × Nat) :=
  match pairs with
  | [] => none
  | first :: rest => some (rest.foldl (fun best entry => if best.2 < entry.2 then entry else best) first)

def select (keys : List String) := maximum (tally keys)

theorem add_nonempty (key : String) (counts : List (String × Nat)) : add key counts ≠ [] := by
  cases counts with
  | nil => simp [add]
  | cons pair rest => obtain ⟨k, n⟩ := pair; simp [add]; split <;> simp

theorem fold_nonempty (keys : List String) (counts : List (String × Nat)) (h : counts ≠ []) :
    keys.foldl (fun acc key => add key acc) counts ≠ [] := by
  induction keys generalizing counts with
  | nil => exact h
  | cons first rest ih => exact ih _ (add_nonempty first counts)

theorem guarded_has_pair (keys : List String) (h : keys ≠ []) :
    ∃ pair, select keys = some pair := by
  have nonempty : tally keys ≠ [] := by
    cases keys with
    | nil => contradiction
    | cons first rest => exact fold_nonempty rest _ (add_nonempty first [])
  cases output : tally keys with
  | nil => exact (nonempty output).elim
  | cons first rest =>
    exact ⟨rest.foldl (fun best entry => if best.2 < entry.2 then entry else best) first,
      by simp [select, output, maximum]⟩

theorem clearing_counterexample (keys : List String) :
    maximum ((tally keys).take 0) = none := rfl

end Sigfactory.Tally

open Sigfactory.Tally

def main : IO Unit := do
  for keys in [[], ["a"], ["a", "b"], ["b", "a"], ["a", "b", "b"], ["b", "a", "a", "b"]] do
    for mode in ["plain", "clear", "lie"] do
      let selected := if mode == "clear" then maximum ((tally keys).take 0) else select keys
      let expected := if keys.isEmpty && mode != "lie" then "guard"
                      else (selected.map fun (key, n) => s!"{key} {n}").getD "nil"
      IO.println s!"{(if keys.isEmpty then "-" else String.intercalate "" keys)} {mode} {expected}"

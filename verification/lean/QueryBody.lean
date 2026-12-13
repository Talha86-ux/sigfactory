-- The empty-list guard precedes removal of blank elements. Model
-- subsequent failures separately from the initial ArgumentError.
import Std

namespace Sigfactory.QueryBody

inductive Result where
  | empty
  | failed
  | relation (model : Nat)
  deriving DecidableEq

def run (model : Nat) (args : List (Option Nat))
    (bang : List Nat → Bool) : Result :=
  match args with
  | [] => .empty
  | _ :: _ => if bang (args.filterMap id) then .relation model else .failed

theorem guard (m : Nat) (args : List (Option Nat)) (bang : List Nat → Bool) :
    run m args bang = .empty ↔ args = [] := by
  cases args with
  | nil => simp [run]
  | cons a as => simp [run]; split <;> simp

theorem normal {m r : Nat} {args : List (Option Nat)} {bang : List Nat → Bool}
    (h : run m args bang = .relation r) : m = r := by
  cases args with
  | nil => contradiction
  | cons a as => simp [run] at h; split at h <;> simp_all

def covered (declared observed : List Nat) : Bool :=
  declared.all (fun x => observed.contains x)

theorem supported {declared observed : List Nat} (h : covered declared observed = true)
    (m : Nat) (x : Nat) (hx : x ∈ declared) :
    x ∈ observed ∧ run m [some x] (fun _ => true) = .relation m := by
  simp [covered] at h
  exact ⟨h x hx, rfl⟩

example : run 0 [none] List.isEmpty = .relation 0 := by decide
example : run 0 [] List.isEmpty = .empty := by decide

end Sigfactory.QueryBody

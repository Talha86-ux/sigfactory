import Std

namespace Sigfactory.Actions

inductive Filter where
  | all
  | only (names : List String)
  | except (names : List String)

def applies (name : String) : Filter → Bool
  | .all => true
  | .only names => names.contains name
  | .except names => !(names.contains name)

inductive Outcome where
  | raised | stopped | empty | found
  deriving DecidableEq

-- A fresh controller, one callback, no other writes. A performed
-- response stops dispatch only if the callback actually ran.
def dispatch (runs bang hit performed : Bool) : Outcome :=
  if !runs then .empty
  else if bang && !hit then .raised
  else if performed then .stopped
  else if hit then .found else .empty

theorem required_iff (name : String) (filter : Filter) (bang : Bool) :
    (∀ hit performed, dispatch (applies name filter) bang hit performed ≠ .empty) ↔
      applies name filter && bang = true := by
  cases h : applies name filter <;> cases bang <;> decide

theorem reachable (runs bang : Bool) :
    ∃ hit performed, dispatch runs bang hit performed = .found ∨
                     dispatch runs bang hit performed = .empty := by
  exact ⟨true, false, by cases runs <;> cases bang <;> decide⟩

def label : Outcome → String
  | .raised => "raised"
  | .stopped => "stopped"
  | .empty => "empty"
  | .found => "found"

end Sigfactory.Actions

open Sigfactory.Actions

def main : IO Unit := do
  for (mode, filter) in [("all", Filter.all), ("only", .only ["show"]), ("except", .except ["show"])] do
    for name in ["show", "index"] do
      for bang in [false, true] do
        for hit in [false, true] do
          for performed in [false, true] do
            let out := dispatch (applies name filter) bang hit performed
            IO.println s!"{mode} {name} {bang} {hit} {performed} {label out}"

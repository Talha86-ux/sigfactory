-- One save inside an update, with no enclosing transaction. Rollback
-- before the status assignment differs from rollback at commit time.
import Std

namespace Sigfactory.Update

inductive Phase where
  | success | abort | beforeUpdate | afterUpdate | beforeCommit | afterCommit
  deriving DecidableEq

inductive Outcome where
  | normal (status : Option Bool)
  | raised
  deriving DecidableEq

structure Result where
  outcome : Outcome
  persisted : Bool
  deriving DecidableEq

def run (bang : Bool) : Phase → Result
  | .success | .afterCommit => ⟨.normal (some true), true⟩
  | .abort => ⟨if bang then .raised else .normal (some false), false⟩
  | .beforeUpdate | .afterUpdate => ⟨.normal none, false⟩
  | .beforeCommit => ⟨.normal (some true), false⟩

def allows (bang : Bool) (v : Option Bool) : Prop :=
  v = none ∨ v = some true ∨ (bang = false ∧ v = some false)

theorem exactRange (bang : Bool) (v : Option Bool) :
    allows bang v ↔ ∃ p, (run bang p).outcome = .normal v := by
  constructor
  · rintro (rfl | rfl | ⟨rfl, rfl⟩)
    · exact ⟨.beforeUpdate, rfl⟩
    · exact ⟨.success, rfl⟩
    · exact ⟨.abort, rfl⟩
  · rintro ⟨p, hp⟩
    cases bang <;> cases p <;> simp [run] at hp <;> simp_all [allows]

theorem trueRolledBack (bang : Bool) (p : Phase) :
    ((run bang p).outcome = .normal (some true) ∧
     (run bang p).persisted = false) ↔ p = .beforeCommit := by
  cases bang <;> cases p <;> decide

def casesToConformance : List (String × Phase) :=
  [("success", .success), ("abort", .abort), ("before_update", .beforeUpdate),
   ("after_update", .afterUpdate), ("before_commit", .beforeCommit), ("after_commit", .afterCommit)]

end Sigfactory.Update

open Sigfactory.Update

def main : IO Unit := do
  for (name, bang) in [("update", false), ("update!", true), ("paid!", true), ("toggle!", false)] do
    for (event, phase) in casesToConformance do
      let result := run bang phase
      let status := match result.outcome with
        | .normal (some b) => toString b
        | .normal none => "nil"
        | .raised => "raised"
      IO.println s!"{name} {event} {status} {result.persisted}"

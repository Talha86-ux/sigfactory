-- One save inside an update, with no enclosing transaction. Rollback
-- before the status assignment differs from rollback at commit time.
import Std

namespace Sigfactory.Updates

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

-- The checker below holds a written status type to `allows`, for the
-- update and update! of one run.

def allowed (bang : Bool) (v : Option Bool) : Bool :=
  v == none || v == some true || (!bang && v == some false)

theorem allowed_iff (bang : Bool) (v : Option Bool) : allowed bang v = true ↔ allows bang v := by
  cases bang <;> rcases v with _ | _ | _ <;> simp [allowed, allows]

-- The status type a signature gives: `bool?`, `true?`, or any other.
inductive Status where
  | boolOrNil
  | trueOrNil
  | other
  deriving DecidableEq

def admits : Status → Option Bool → Bool
  | .boolOrNil, _ => true
  | .trueOrNil, v => v == none || v == some true
  | .other, _ => false

-- The written status admits exactly the normal results of the save.
def statusWritten (bang : Bool) (written : Status) : Bool :=
  [none, some true, some false].all fun v => admits written v == allowed bang v

theorem written_status_is_the_exact_range (bang : Bool) (written : Status) (h : statusWritten bang written = true)
    (v : Option Bool) : admits written v = true ↔ ∃ p, (run bang p).outcome = .normal v := by
  rw [← exactRange, ← allowed_iff]
  cases bang <;> cases written <;> rcases v with _ | _ | _ <;> simp_all [statusWritten, admits, allowed]

end Sigfactory.Updates

open Sigfactory.Updates

def main : IO Unit := do
  for (name, bang) in [("update", false), ("update!", true), ("paid!", true), ("toggle!", false)] do
    for (event, phase) in casesToConformance do
      let result := run bang phase
      let status := match result.outcome with
        | .normal (some b) => toString b
        | .normal none => "nil"
        | .raised => "raised"
      IO.println s!"{name} {event} {status} {result.persisted}"

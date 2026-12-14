-- Each host supplies either no reader or a finite set of return tags.
-- A shared reader must work on every host and cover every observed result.
import Std

namespace Sigfactory.Concerns

abbrev Host := Option (List Nat)

def safe (hosts : List Host) (allowed : List Nat) : Prop :=
  ∀ h ∈ hosts, ∃ results, h = some results ∧ ∀ t ∈ results, t ∈ allowed

def check (hosts : List Host) (allowed : List Nat) : Bool :=
  hosts.all fun h => match h with
    | none => false
    | some ts => ts.all (fun t => allowed.contains t)

theorem correct (hosts : List Host) (allowed : List Nat) :
    check hosts allowed = true ↔ safe hosts allowed := by
  unfold safe check
  rw [List.all_eq_true]
  apply forall_congr'
  intro h
  apply forall_congr'
  intro _
  cases h <;> simp

def possible (hosts : List Host) (t : Nat) : Prop :=
  ∃ results, some results ∈ hosts ∧ t ∈ results

theorem necessary (hosts : List Host) (allowed : List Nat) (ok : safe hosts allowed) :
    ∀ t, possible hosts t → t ∈ allowed := by
  rintro t ⟨results, h, mem⟩
  obtain ⟨actual, eq, incl⟩ := ok _ h
  cases eq
  exact incl t mem

theorem missing (hosts : List Host) (absent : none ∈ hosts) :
    ∀ allowed, ¬ safe hosts allowed := by
  intro allowed ok
  obtain ⟨_, h, _⟩ := ok _ absent
  cases h

-- Adding another host can invalidate a previously usable reader.
example : safe [some [0]] [0] ∧ ¬ safe [some [0], none] [0] :=
  ⟨(correct _ _).mp (by decide), missing _ (by decide) _⟩

def loadRecord (model : String) (descendants : List String) (tag : Option String) : Option String :=
  match tag with
  | none => some model
  | some kind => if kind ∈ model :: descendants then some kind else none

theorem loaded_record_is_compatible (model : String) (descendants : List String)
    (tag : Option String) (result : String)
    (loaded : loadRecord model descendants tag = some result) :
    result = model ∨ result ∈ descendants := by
  cases tag with
  | none => simp [loadRecord] at loaded; exact Or.inl loaded.symm
  | some kind =>
    by_cases member : kind ∈ model :: descendants
    · simp [loadRecord, member] at loaded
      subst result
      simpa using member
    · simp [loadRecord, member] at loaded

end Sigfactory.Concerns

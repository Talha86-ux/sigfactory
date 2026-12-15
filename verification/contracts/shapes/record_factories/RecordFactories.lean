import Std

-- A zero-argument class factory binds `Model.create!` to a local, writes
-- only known child associations on it, and returns that local. On normal
-- completion it returns the created record; a failing child write raises
-- and returns nothing. The checker below holds the written signatures to
-- that return type for each factory the contract found.
namespace Sigfactory.RecordFactories

def factoryResult {α : Type} (created : Option α) (associationCompleted : Bool) : Option α :=
  if associationCompleted then created else none

theorem factory_keeps_created_record {α : Type} (record : α) :
    factoryResult (some record) true = some record := rfl

theorem failed_association_has_no_factory_result {α : Type} (record : α) :
    factoryResult (some record) false = none := rfl

/-- The singleton method type that the signatures give a factory name. -/
def methodOf (written : List (String × String)) (name : String) : Option String :=
  (written.find? (fun entry => entry.1 == name)).map (·.2)

/-- Whether every factory the contract found is declared as a zero-argument
singleton method returning the model. -/
def declared (owner : String) (written : List (String × String)) (factories : List String) : Bool :=
  factories.all (fun name => methodOf written name == some ("() -> " ++ owner))

/-- A factory that passes the check returns the model with no arguments. -/
theorem declared_factories_return_owner (owner : String) (written : List (String × String))
    (factories : List String) (checked : declared owner written factories = true)
    (name : String) (member : name ∈ factories) :
    methodOf written name = some ("() -> " ++ owner) := by
  simp [declared] at checked
  exact checked name member

/-- A factory left out of the signatures does not pass. -/
theorem a_missing_factory_is_refused (owner : String) (written : List (String × String))
    (factories : List String) (name : String) (member : name ∈ factories)
    (missing : methodOf written name = none) :
    declared owner written factories = false := by
  cases h : declared owner written factories
  · rfl
  · simp [declared] at h
    have found := h name member
    simp [missing] at found

end Sigfactory.RecordFactories

open Sigfactory.RecordFactories in
def main : IO Unit := do
  for (label, completed) in [("completed", true), ("failed", false)] do
    let answer := match factoryResult (some "record") completed with
      | some value => value
      | none => "none"
    IO.println s!"{label} {answer}"


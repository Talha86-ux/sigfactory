import Std

-- Bounded string builders: a zero-argument class method built from
-- literal strings, character ranges, integer-range maps, `sample` on a
-- nonempty array, and `join` returns a String. Sampling an empty array
-- yields nil and is refused. The checker below holds the written
-- signatures to `() -> ::String` and checks each inferred tree.
namespace Sigfactory.StringBuilders

inductive StringBuild where
  | literal
  | alphabet (count : Nat)
  | mapped (count : Nat) (body : StringBuild)
  | sample (input : StringBuild)
  | join (input : StringBuild)

inductive StringShape where
  | string
  | array (count : Nat)
  deriving DecidableEq

def inferStringBuild : StringBuild → Option StringShape
  | .literal => some .string
  | .alphabet count => some (.array count)
  | .mapped count body =>
    match inferStringBuild body with
    | some .string => some (.array count)
    | _ => none
  | .sample input =>
    match inferStringBuild input with
    | some (.array (Nat.succ _)) => some .string
    | _ => none
  | .join input =>
    match inferStringBuild input with
    | some (.array _) => some .string
    | _ => none

theorem empty_sample_has_no_string_claim : inferStringBuild (.sample (.alphabet 0)) = none := rfl

theorem joining_empty_letters_returns_string : inferStringBuild (.join (.alphabet 0)) = some .string := rfl

/-- The singleton method type that the signatures give a builder name. -/
def methodOf (written : List (String × String)) (name : String) : Option String :=
  (written.find? (fun entry => entry.1 == name)).map (·.2)

/-- Whether every builder in the report infers a String and is declared as
a zero-argument singleton method returning `::String`. -/
def declared (written : List (String × String)) (builders : List (String × StringBuild)) : Bool :=
  builders.all (fun entry => inferStringBuild entry.2 == some .string && methodOf written entry.1 == some "() -> ::String")

/-- A builder that passes the check infers String and returns `::String`. -/
theorem declared_builders_return_string (written : List (String × String))
    (builders : List (String × StringBuild)) (checked : declared written builders = true)
    (name : String) (tree : StringBuild) (member : (name, tree) ∈ builders) :
    inferStringBuild tree = some .string ∧ methodOf written name = some "() -> ::String" := by
  simp [declared] at checked
  exact checked name tree member

/-- A builder left out of the signatures does not pass. -/
theorem a_missing_builder_is_refused (written : List (String × String))
    (builders : List (String × StringBuild)) (name : String) (tree : StringBuild)
    (member : (name, tree) ∈ builders) (missing : methodOf written name = none) :
    declared written builders = false := by
  cases h : declared written builders
  · rfl
  · simp [declared] at h
    have found := (h name tree member).2
    simp [missing] at found

end Sigfactory.StringBuilders

open Sigfactory.StringBuilders in
def main : IO Unit := do
  let cases : List (String × StringBuild) := [
    ("nonempty_sample", .sample (.alphabet 26)),
    ("empty_sample", .sample (.alphabet 0)),
    ("empty_join", .join (.alphabet 0)),
    ("joined_groups", .join (.mapped 3 (.join (.mapped 3 (.sample (.alphabet 26))))))
  ]
  for (label, tree) in cases do
    let answer := match inferStringBuild tree with
      | some .string => "string"
      | some (.array _) => "array"
      | none => "none"
    IO.println s!"{label} {answer}"

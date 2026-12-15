import Std

-- select and reselect on an Active Record model, its relation, and its
-- collection. With fields and no block, select spawns a relation of the
-- same model; with a block and no field it filters the records into an
-- Array; with both, or with neither, it raises. reselect with fields
-- spawns a relation too. The checker below holds the written overloads
-- to an arm of the model's columns that gives the model's relation, and
-- for select to an arm of a block that gives an Array of its records.
namespace Sigfactory.SelectedColumns

inductive Outcome where
  | relation
  | array
  | raises
  deriving DecidableEq, Repr

/-- What `QueryMethods#select` does with how many fields and a block. -/
def select (fields : Nat) (block : Bool) : Outcome :=
  match block, fields with
  | true, 0 => .array
  | true, _ + 1 => .raises
  | false, 0 => .raises
  | false, _ + 1 => .relation

/-- What `QueryMethods#reselect` does with how many fields. -/
def reselect (fields : Nat) : Outcome :=
  match fields with
  | 0 => .raises
  | _ + 1 => .relation

theorem fields_give_a_relation (n : Nat) : select (n + 1) false = .relation := rfl
theorem a_block_gives_an_array : select 0 true = .array := rfl
theorem a_block_with_fields_raises (n : Nat) : select (n + 1) true = .raises := rfl
theorem reselect_fields_give_a_relation (n : Nat) : reselect (n + 1) = .relation := rfl

/-- One written overload: the alternatives each required positional and
the rest take (a union of symbols is its symbols), the type of the
block's one parameter, and the return. -/
structure Arm where
  required : List (List String)
  rest : Option (List String)
  block : Option String
  returns : String
  deriving Repr

def symbols (columns : List String) : List String := columns.map (":" ++ ·)

/-- An arm that takes one or more of the model's columns and gives its
relation. -/
def columnArm (model : String) (columns : List String) (arm : Arm) : Bool :=
  arm.required == [symbols columns] && arm.rest == some (symbols columns) &&
    arm.block == none && arm.returns == model ++ "::_Query"

/-- An arm that takes a block of one record and no field and gives an
Array of records. -/
def blockArm (model : String) (arm : Arm) : Bool :=
  arm.required == [] && arm.rest == none && arm.block == some model &&
    arm.returns == "::Array[" ++ model ++ "]"

def selects (model : String) (columns : List String) (arms : List Arm) : Bool :=
  arms.any (columnArm model columns) && arms.any (blockArm model)

def reselects (model : String) (columns : List String) (arms : List Arm) : Bool :=
  arms.any (columnArm model columns)

/-- An accepted select has an arm whose fields are the model's columns
and whose return is the model's relation: the outcome of `select` with
one or more fields. -/
theorem accepted_select_gives_the_relation (model : String) (columns : List String)
    (arms : List Arm) (checked : selects model columns arms = true) :
    ∃ arm ∈ arms, arm.returns = model ++ "::_Query" ∧ arm.block = none := by
  simp only [selects, Bool.and_eq_true, List.any_eq_true] at checked
  obtain ⟨arm, member, found⟩ := checked.1
  simp only [columnArm, Bool.and_eq_true, beq_iff_eq] at found
  exact ⟨arm, member, found.2, found.1.2⟩

/-- A select with no arm of the columns is refused. -/
theorem select_without_the_columns_is_refused (model : String) (columns : List String)
    (arms : List Arm) (none : arms.all (fun arm => !columnArm model columns arm) = true) :
    selects model columns arms = false := by
  cases h : selects model columns arms
  · rfl
  · simp [selects] at h
    obtain ⟨arm, member, found⟩ := h.1
    simp at none
    have := none arm member
    simp [found] at this

end Sigfactory.SelectedColumns

open Sigfactory.SelectedColumns in
def main : IO Unit := do
  for (label, fields, block) in [
    ("select_fields", 2, false),
    ("select_block", 0, true),
    ("select_both", 1, true),
    ("select_neither", 0, false)
  ] do
    IO.println s!"{label} {repr (select fields block)}"
  IO.println s!"reselect_fields {repr (reselect 1)}"

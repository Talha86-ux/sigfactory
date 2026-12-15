import Std

-- A relation as the value of a where key. Active Record's predicate
-- builder hands a relation to its relation handler, which writes
-- `key IN (subquery)`; a relation that selects nothing first selects its
-- model's primary key, and raises where that key is composite. A
-- belongs_to key reads a relation the same way, through the primary key
-- of the association. The checker holds each written key of
-- query_attributes to an arm of the subquery type, and the relation of a
-- model with the implicit id to the marker that makes it one.
namespace Sigfactory.Subqueries

inductive PrimaryKey where
  | single
  | composite
  | none
  deriving DecidableEq, Repr

inductive Outcome where
  | subquery
  | raises
  | noColumn
  deriving DecidableEq, Repr

/-- What the relation handler does with a relation as a where value. -/
def handle (selects : Bool) (key : PrimaryKey) : Outcome :=
  if selects then .subquery
  else match key with
    | .single => .subquery
    | .composite => .raises
    | .none => .noColumn

theorem a_selecting_relation_is_a_subquery (key : PrimaryKey) : handle true key = .subquery := by
  simp [handle]

theorem a_relation_of_a_single_key_is_a_subquery (selects : Bool) : handle selects .single = .subquery := by
  cases selects <;> rfl

theorem a_relation_of_a_composite_key_with_no_select_raises : handle false .composite = .raises := rfl

/-- The relation of a model with the implicit id declares this. -/
def marker : String := "(?untyped) -> untyped"

/-- Every key takes the subquery type, and a keyed model's relation
declares the marker once. -/
def certified (subquery : String) (keys : List (String × List String)) (keyed : Bool) (written : List String) : Bool :=
  keys.all (fun key => key.2.contains subquery) && (!keyed || written == [marker])

/-- An accepted key takes a relation. -/
theorem certified_keys_take_a_relation (subquery : String) (keys : List (String × List String))
    (keyed : Bool) (written : List String) (checked : certified subquery keys keyed written = true)
    (key : String × List String) (member : key ∈ keys) : key.2.contains subquery = true := by
  simp only [certified, Bool.and_eq_true, List.all_eq_true] at checked
  exact checked.1 key member

/-- A key that does not take the subquery type is refused. -/
theorem a_key_without_the_arm_is_refused (subquery : String) (keys : List (String × List String))
    (keyed : Bool) (written : List String) (key : String × List String) (member : key ∈ keys)
    (missing : key.2.contains subquery = false) : certified subquery keys keyed written = false := by
  cases h : certified subquery keys keyed written
  · rfl
  · have := certified_keys_take_a_relation subquery keys keyed written h key member
    rw [missing] at this
    cases this

end Sigfactory.Subqueries

open Sigfactory.Subqueries in
def main : IO Unit := do
  for (label, selects, key) in [
    ("select_single", true, PrimaryKey.single),
    ("bare_single", false, PrimaryKey.single),
    ("bare_composite", false, PrimaryKey.composite),
    ("bare_none", false, PrimaryKey.none)
  ] do
    IO.println s!"{label} {repr (handle selects key)}"

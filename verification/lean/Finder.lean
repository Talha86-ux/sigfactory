-- Normal returns on a single record query, distinct from a miss that
-- raises. Neither this model nor the checker guarantees that a row exists.
import Std

namespace Sigfactory.Finder

inductive Outcome (α : Type) where
  | missing
  | record (a : α)
  | raised
  deriving DecidableEq

def run (bang : Bool) (rows : List α) : Outcome α :=
  match rows with
  | [] => if bang then .raised else .missing
  | x :: _ => .record x

theorem miss (bang : Bool) (rows : List α) :
    run bang rows = .missing ↔ bang = false ∧ rows = [] := by
  cases rows <;> cases bang <;> simp [run]

theorem normal (rows : List α) (h : run true rows ≠ .raised) :
    ∃ a, a ∈ rows ∧ run true rows = .record a := by
  cases rows with
  | nil => contradiction
  | cons a rest => exact ⟨a, List.mem_cons_self, rfl⟩

def nullable (bang : Bool) := !bang

theorem exactNullable (bang : Bool) :
    nullable bang = true ↔ ∃ rows : List Nat, run bang rows = .missing := by
  simp [miss, nullable]

theorem filterPreserves (rows : List α) (p : α → Bool) (x : α)
    (h : x ∈ rows.filter p) : x ∈ rows := (List.mem_filter.mp h).1

-- A fixture accessor of Active Record's test fixtures, on labels that exist:
-- one label gives its record, none gives every record of the set, and two or
-- more give theirs in order.
inductive Access (α : Type) where
  | single (a : α)
  | many (as : List α)
  deriving DecidableEq

def access (all names : List α) : Access α :=
  match names with
  | [name] => .single name
  | [] => .many all
  | names => .many names

theorem accessOne (all : List α) (name : α) : access all [name] = .single name := rfl

theorem accessNone (all : List α) : access all [] = .many all := rfl

theorem accessMany (all : List α) (a b : α) (rest : List α) :
    access all (a :: b :: rest) = .many (a :: b :: rest) := rfl

end Sigfactory.Finder

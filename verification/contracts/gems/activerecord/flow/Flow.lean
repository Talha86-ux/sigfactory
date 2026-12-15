-- Normal returns on a single record query, distinct from a miss that
-- raises. Neither this model nor the checker guarantees that a row exists.
import Std

namespace Sigfactory.Flow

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

-- The checkers below hold the written finders and fixture accessors to
-- the two models above, for the names of one run.

-- One written overload of `find_by` or `find_by!`: the one key it takes,
-- the class it gives, and whether it gives nil too. Any other shape of
-- overload is `none`.
structure Finder where
  key : String
  gives : String
  optional : Bool
  deriving DecidableEq

-- Each overload gives the model, with nil exactly where the finder can
-- miss (`nullable`), and the overloads take each typed column once.
def findersWritten (bang : Bool) (target : String) (keys : List String) (written : List (Option Finder)) : Bool :=
  written.all (fun overload => match overload with
    | some finder => finder.gives == target && finder.optional == nullable bang
    | none => false) &&
  ((written.filterMap id).map (·.key)).isPerm keys

theorem a_finder_of_another_class_is_refused (bang : Bool) (target other key : String) (keys : List String)
    (rest : List (Option Finder)) (differs : other ≠ target) :
    findersWritten bang target keys (some ⟨key, other, nullable bang⟩ :: rest) = false := by
  simp [findersWritten, differs]

-- One written overload of a fixture accessor: one label gives the model,
-- none gives an Array of it, and two or more labels give an Array. A label
-- is a union, read as its members in order.
inductive Accessor where
  | one (labels : List String) (owner : String)
  | every (owner : String)
  | several (labels : List String) (owner : String)
  | other
  deriving DecidableEq

-- The three arms that `access` proves, in that order, with the labels of
-- the set and any String.
def accessorWritten (labels : List String) (owner : String) (written : List Accessor) : Bool :=
  written == [.one labels owner, .every owner, .several labels owner]

end Sigfactory.Flow

-- One record across build, assignment, a refused save, a successful
-- save, reload, and destroy, and what the reader of a column gives in
-- each phase. A validation and the database constraint are different
-- refusals, and a default is not a NOT NULL column.
import Std

namespace Sigfactory.SavedColumnReaders

inductive Phase where
  | built | assigned | rejected | saved | reloaded | destroyed
  deriving DecidableEq

-- The row is in the database, or was: destroy keeps the values and the id.
def stored : Phase → Bool
  | .saved | .reloaded | .destroyed => true
  | .built | .assigned | .rejected => false

-- The id appears only after a successful save.
def idOf (phase : Phase) : Option Nat := if stored phase then some 1 else none

theorem id_follows_a_successful_save (phase : Phase) :
    idOf phase ≠ none ↔ stored phase = true := by
  cases phase <;> decide

-- One reader type for every phase needs nil: a record from `new` has no id.
theorem a_shared_id_type_admits_none : ∃ phase, idOf phase = none :=
  ⟨.built, rfl⟩

inductive Refusal where
  | validation | database
  deriving DecidableEq

-- A missing required association refuses the save before a row is
-- written. A row with NULL in a NOT NULL column is the database's refusal.
def refusal : Phase → Option Refusal
  | .rejected => some .validation
  | .built | .assigned | .saved | .reloaded | .destroyed => none

theorem refused_save_writes_no_id :
    idOf .rejected = none ∧ refusal .rejected = some .validation :=
  ⟨rfl, rfl⟩

inductive Kind where
  | integer | bigint | string | text | boolean | datetime | other
  deriving DecidableEq

-- A column as the contract reads it: its kind, whether it is NOT NULL,
-- and whether its reader is the kind's own decoder with nothing between.
structure Column where
  kind : Kind
  required : Bool
  plain : Bool
  deriving DecidableEq

-- The reader gives a value on a record that is not stored only when the
-- code assigned one. On a stored record a NOT NULL column holds a value,
-- because the database refused a row without one.
def givesValue (column : Column) (assigned : Bool) (phase : Phase) : Bool :=
  if stored phase then column.required || assigned else assigned

-- So the reader keeps its nil in the signatures, whatever the column.
theorem a_record_from_new_gives_nil (column : Column) :
    givesValue column false .built = false := rfl

-- The columns the contract names.
def named (kinds : List Kind) (column : Column) : Bool :=
  column.required && column.plain && column.kind != .other && kinds.contains column.kind

def allNamed (kinds : List Kind) (columns : List Column) : Bool :=
  columns.all (named kinds)

theorem named_gives_a_value_once_saved (kinds : List Kind) (column : Column)
    (h : named kinds column = true) (assigned : Bool) (phase : Phase) (saved : stored phase = true) :
    givesValue column assigned phase = true := by
  unfold named at h
  simp at h
  simp [givesValue, saved, h.1.1.1]

theorem all_named_give_values (kinds : List Kind) (columns : List Column)
    (checked : allNamed kinds columns = true) (column : Column) (mem : column ∈ columns)
    (assigned : Bool) (phase : Phase) (saved : stored phase = true) :
    givesValue column assigned phase = true :=
  named_gives_a_value_once_saved kinds column (List.all_eq_true.mp checked column mem) assigned phase saved

end Sigfactory.SavedColumnReaders

-- What one reader can promise across build, assignment, a refused save,
-- a successful save, reload, and destroy. Validation and the database
-- constraint are different refusals. A default is not a NOT NULL column.
import Std

namespace Sigfactory.RecordState

inductive Phase where
  | built | assigned | rejected | saved | reloaded | destroyed
  deriving DecidableEq

structure View where
  id : Option Nat
  customerId : Option Nat
  status : Option String
  persisted : Bool
  deriving DecidableEq

-- status is the enum default, present before any save. id appears only
-- after a successful save, and destroy leaves it. customerId appears when
-- it is assigned, which can be before the row exists.
def view : Phase → View
  | .built => ⟨none, none, some "pending", false⟩
  | .assigned => ⟨none, some 1, some "pending", false⟩
  | .rejected => ⟨none, none, some "pending", false⟩
  | .saved => ⟨some 1, some 1, some "pending", true⟩
  | .reloaded => ⟨some 1, some 1, some "pending", true⟩
  | .destroyed => ⟨some 1, some 1, some "pending", false⟩

def idKnown : Phase → Bool
  | .saved | .reloaded | .destroyed => true
  | .built | .assigned | .rejected => false

theorem id_follows_a_successful_save (phase : Phase) :
    ((view phase).id ≠ none) ↔ idKnown phase = true := by
  cases phase <;> decide

theorem a_shared_id_type_admits_none :
    ∃ phase, (view phase).id = none :=
  ⟨.built, rfl⟩

theorem status_is_filled_in_every_phase (phase : Phase) :
    (view phase).status = some "pending" := by
  cases phase <;> rfl

theorem customer_id_is_absent_until_assigned (phase : Phase) :
    phase = .built ∨ phase = .rejected → (view phase).customerId = none := by
  intro which
  cases which <;> subst phase <;> rfl

inductive Refusal where
  | validation | database

-- A missing customer refuses the save before a row is written.
-- Writing a null customer_id directly is the database constraint.
def refusal : Phase → Option Refusal
  | .rejected => some .validation
  | .built | .assigned | .saved | .reloaded | .destroyed => none

theorem refused_save_writes_no_id :
    (view .rejected).id = none ∧ refusal .rejected = some .validation :=
  ⟨rfl, rfl⟩

end Sigfactory.RecordState

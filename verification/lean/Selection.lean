-- Base-table symbol projections for an ordinary inner join without
-- custom SQL, eager loading or a change of the selected base model.
import Std

namespace Sigfactory.Selection

inductive Column where
  | status | total
  deriving DecidableEq

inductive Op where
  | add (c : Column)
  | replace (c : Column)
  | joinCustomer
  | newest
  deriving DecidableEq

-- Empty SELECT list means the default projection, not zero readers.
def sql (cols : List Column) : Op → List Column
  | .add c => c :: cols
  | .replace c => [c]
  | .joinCustomer | .newest => cols

structure State where
  implicitAll : Bool
  status : Bool
  total : Bool
  deriving DecidableEq

def summarize (cols : List Column) : State :=
  ⟨cols.isEmpty, cols.contains .status, cols.contains .total⟩

def step (s : State) : Op → State
  | .add .status => ⟨false, true, s.total⟩
  | .add .total => ⟨false, s.status, true⟩
  | .replace .status => ⟨false, true, false⟩
  | .replace .total => ⟨false, false, true⟩
  | .joinCustomer | .newest => s

def reads (s : State) : Column → Bool
  | .status => s.implicitAll || s.status
  | .total => s.implicitAll || s.total

theorem simulate (cols : List Column) (op : Op) :
    step (summarize cols) op = summarize (sql cols op) := by
  cases op with
  | add c | replace c => cases c <;> simp [step, summarize, sql]
  | joinCustomer | newest => rfl

theorem chain (ops : List Op) (cols : List Column) :
    (ops.foldl step (summarize cols)) = summarize (ops.foldl sql cols) := by
  induction ops generalizing cols with
  | nil => rfl
  | cons op rest ih => simp only [List.foldl_cons, simulate, ih]

theorem readable (ops : List Op) (c : Column) :
    reads (ops.foldl step (summarize [])) c = true ↔
      ops.foldl sql [] = [] ∨ c ∈ ops.foldl sql [] := by
  rw [chain]
  cases c <;> simp [reads, summarize]

example : reads (step (summarize []) (.add .status)) .total = false := by decide
example : reads (step (summarize [.total]) (.replace .status)) .total = false := by decide

end Sigfactory.Selection

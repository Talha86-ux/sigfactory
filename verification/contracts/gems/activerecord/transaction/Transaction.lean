namespace Sigfactory.Transaction

inductive Case where
  | committed | falseValue | rolledBack | raised | joinedRollback | savepointRollback

inductive Outcome where
  | value | falseValue | nilValue | exception
  deriving DecidableEq

def outcome : Case → Outcome × Bool
  | .committed => (.value, true)
  | .falseValue => (.falseValue, true)
  | .rolledBack | .savepointRollback => (.nilValue, false)
  | .joinedRollback => (.nilValue, true)
  | .raised => (.exception, false)

def checkCase (row : Case × Outcome × Bool) : Bool := outcome row.1 == row.2

inductive ClosedResult where
  | nilValue | trueValue | committed | fullyCommitted | rolledBack | fullyRolledBack | invalidated
  deriving DecidableEq

def checkHandles (allowed : List ClosedResult) (observed : List (ClosedResult × Bool)) : Bool :=
  observed.all fun (status, opened) => allowed.contains status && opened == (status == .nilValue)

theorem boolean_only_loses_committed_state :
    checkHandles [.trueValue] [(.fullyCommitted, false)] = false := by decide

end Sigfactory.Transaction

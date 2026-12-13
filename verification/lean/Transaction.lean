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

theorem joined_rollback_can_persist : outcome .joinedRollback = (.nilValue, true) := rfl

theorem false_can_commit : outcome .falseValue = (.falseValue, true) := rfl

inductive ClosedResult where
  | nilValue | trueValue | committed | fullyCommitted | rolledBack | fullyRolledBack | invalidated
  deriving DecidableEq

def checkHandles (allowed : List ClosedResult) (observed : List (ClosedResult × Bool)) : Bool :=
  observed.all fun (status, opened) => allowed.contains status && opened == (status == .nilValue)

theorem boolean_only_loses_committed_state :
    checkHandles [.trueValue] [(.fullyCommitted, false)] = false := by decide

end Sigfactory.Transaction

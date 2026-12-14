namespace Sigfactory.ReaderExpressions

inductive Receiver where
  | nilValue | blankString | nonblankString | integer | time

inductive Shape where
  | boolean | strings | optionalInteger
  deriving DecidableEq

inductive Operation where
  | presence | split | guardedDifference

def presence : Receiver → Bool
  | .nilValue | .blankString => false
  | _ => true

def splitResult : Receiver → Option Shape
  | .blankString | .nonblankString => some .strings
  | _ => none

def resultShape : Operation → Shape
  | .presence => .boolean
  | .split => .strings
  | .guardedDifference => .optionalInteger

def checkResult (claim : Operation × Shape) : Bool := resultShape claim.1 == claim.2

theorem split_normal_result_is_array (receiver : Receiver) (shape : Shape) :
    splitResult receiver = some shape → shape = .strings := by
  cases receiver <;> simp [splitResult] <;> intro h <;> exact h.symm

inductive DifferenceResult where
  | returned (value : Option Int)
  | noReceiver
  | invalidOperand
  deriving DecidableEq

def floorDifference (left right floor : Int) : Int :=
  if floor ≤ left - right then left - right else floor

def guardedDifference (initial reread operand : Option Int) (floor : Int) : DifferenceResult :=
  match initial, reread, operand with
  | none, _, _ => .returned none
  | some _, none, _ => .noReceiver
  | some _, some _, none => .invalidOperand
  | some _, some left, some right => .returned (some (floorDifference left right floor))

theorem difference_respects_floor (left right floor : Int) :
    floor ≤ floorDifference left right floor := by
  unfold floorDifference
  split
  · assumption
  · exact Int.le_refl _

theorem guard_does_not_protect_second_operand (left floor : Int) :
    guardedDifference (some left) (some left) none floor = .invalidOperand := rfl

end Sigfactory.ReaderExpressions

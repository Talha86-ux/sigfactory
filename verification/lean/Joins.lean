-- One base row and at most one matching target. A returned SQL NULL
-- differs from an absent result row and from a later association miss.
import Std

namespace Sigfactory.Joins

def emits (outer matched : Bool) : Bool := outer || matched

def isNull (target matched dataNull : Bool) : Bool :=
  dataNull || (target && !matched)

def nullable (outer target intrinsic : Bool) : Bool :=
  intrinsic || (outer && target)

-- A column's own nullability and the join are the only constraints in
-- this model. Extra predicates can remove witnesses in a real database.
def possible (outer target intrinsic : Bool) : Prop :=
  ∃ matched dataNull : Bool, emits outer matched = true ∧
    (dataNull = true → intrinsic = true) ∧ isNull target matched dataNull = true

theorem exactNull (outer target intrinsic : Bool) :
    nullable outer target intrinsic = true ↔ possible outer target intrinsic := by
  unfold possible
  cases outer <;> cases target <;> cases intrinsic <;> decide

def lookup (cached : Option Bool) (current : Bool) : Bool :=
  cached.getD current

theorem innerMatched {matched : Bool} (h : emits false matched = true) :
    matched = true := by simpa [emits] using h

theorem stable (matched : Bool) (h : emits false matched = true) :
    lookup none matched = true := innerMatched h

-- A cached positive can outlive a deletion. A fresh lookup can fail
-- despite an earlier inner match. Assume no reassignment or stale key.
theorem deleted (cached : Bool) :
    lookup (if cached then some true else none) false = cached := by
  cases cached <;> rfl

example : emits false true = true ∧ lookup none false = false := by decide

end Sigfactory.Joins

-- A normal assertion return versus an assertion failure. Ruby supplies
-- equality, nil identity and predicate observations. Other exceptions and
-- side effects of user-defined predicates are outside this model.
import Std

namespace Sigfactory.Assertions

inductive Check where
  | equal (nilExpected equalValues : Bool)
  | empty (responds emptyValue : Bool)

structure Outcome where
  result : Option Bool
  count : Nat
  deriving DecidableEq

def run : Check → Outcome
  | .equal true _ => ⟨none, 1⟩
  | .equal false same => ⟨if same then some true else none, 1⟩
  | .empty false _ => ⟨none, 1⟩
  | .empty true empty => ⟨if empty then some true else none, 2⟩

theorem normal (c : Check) (b : Bool) (h : (run c).result = some b) : b = true := by
  cases c with
  | equal x y | empty x y => cases x <;> cases y <;> simp [run] at h <;> exact h

theorem equalSuccess (x y : Bool) :
    (run (.equal x y)).result = some true ↔ x = false ∧ y = true := by
  cases x <;> cases y <;> decide

theorem emptySuccess (x y : Bool) :
    (run (.empty x y)).result = some true ↔ x = true ∧ y = true := by
  cases x <;> cases y <;> decide

example : run (.equal true true) = ⟨none, 1⟩ := by decide
example : run (.empty true true) = ⟨some true, 2⟩ := by decide

end Sigfactory.Assertions

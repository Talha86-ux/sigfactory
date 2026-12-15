-- Association scope fallback after a successful callback. A relation here
-- has the required model capabilities. Query evaluation is outside the model.
import Std
namespace Sigfactory.Scopes

inductive Kind where
  | relation | nilValue | falseValue | orderOnly | other
  deriving DecidableEq, Repr

open Kind

def resolve (base result : Kind) : Kind :=
  match result with
  | .nilValue | .falseValue => base
  | x => x

def contract : List Kind := [relation, nilValue, falseValue]

theorem usable (result : Kind) :
    result ∈ contract ↔ resolve relation result = relation := by
  cases result <;> decide

theorem exact (allowed : List Kind) (h : allowed = contract) (result : Kind) :
    result ∈ allowed ↔ resolve relation result = relation := by
  rw [h]
  exact usable result

def hasOrder (k : Kind) : Bool := k == relation || k == orderOnly

example : hasOrder orderOnly ∧ resolve relation orderOnly ≠ relation := by decide

-- Definition and invocation are separate. Two associations can share a
-- target while only one proxy carries a particular method.
structure Association where
  target : Nat
  extensions : List Nat

def answers (association : Association) (method : Nat) : Prop :=
  method ∈ association.extensions

theorem cannotShare (a b : Association) (method : Nat)
    (positive : answers a method) (negative : ¬ answers b method)
    (same : a.target = b.target) :
    ¬ ∃ classify : Nat → Prop, (classify a.target ↔ answers a method) ∧
                               (classify b.target ↔ answers b method) := by
  rintro ⟨classify, ha, hb⟩
  apply negative
  apply hb.mp
  rw [← same]
  exact ha.mpr positive

end Sigfactory.Scopes

-- Synchronous, ungrouped, successful column sums with an integer wrapper.
-- A relation marked none bypasses the active attribute decoder.
import Std

namespace Sigfactory.Aggregate

inductive Path where
  | bypass
  | query (raw : Option Int)

inductive Value where
  | integer (n : Int)
  | wrapped (n : Int)
  | missing
  deriving DecidableEq

def deserialize : Option Int → Value
  | none => .missing
  | some n => .wrapped n

def scalar : Path → Value
  | .bypass => .integer 0
  | .query raw => deserialize (some (raw.getD 0))

inductive Arm where
  | wrapper | zero | integer
  deriving DecidableEq

def admitted (arms : List Arm) : Value → Prop
  | .wrapped _ => .wrapper ∈ arms
  | .integer n => .integer ∈ arms ∨ (.zero ∈ arms ∧ n = 0)
  | .missing => False

theorem soundIff (arms : List Arm) :
    (∀ path, admitted arms (scalar path)) ↔
    .wrapper ∈ arms ∧ (.integer ∈ arms ∨ .zero ∈ arms) := by
  constructor
  · intro h
    exact ⟨h (.query none), by simpa [scalar, admitted] using h .bypass⟩
  · rintro ⟨wrap, zero⟩ path
    cases path with
    | bypass => simpa [scalar, admitted] using zero
    | query raw => exact wrap

theorem exactRange (value : Value) :
    admitted [.wrapper, .zero] value ↔ ∃ path, scalar path = value := by
  constructor
  · cases value with
    | missing => simp [admitted]
    | wrapped n => exact fun _ => ⟨.query (some n), rfl⟩
    | integer n =>
      intro h
      have hn : n = 0 := by simpa [admitted] using h
      subst n
      exact ⟨.bypass, rfl⟩
  · rintro ⟨path, rfl⟩
    exact (soundIff _).mpr (by simp) path

example : scalar (.query none) ≠ scalar .bypass := by decide
example : ¬ admitted [.wrapper] (scalar .bypass) := by simp [admitted, scalar]

end Sigfactory.Aggregate

-- An anonymous keyword rest in Method#parameters can have two meanings.
-- Both methods have a positional rest and no trailing or named keyword slots.
import Std

namespace Sigfactory.Forwarding

inductive Mode where
  | tagged
  | separate

-- A required keyword guarantees that the argument hash is nonempty.
structure Overload where
  minimum : Nat
  requiredKeyword : Bool
  allowsKeyword : Bool
  consistent : requiredKeyword = true → allowsKeyword = true

def Allowed (s : Overload) (n : Nat) (hasKeys : Bool) : Prop :=
  s.minimum ≤ n ∧ (s.requiredKeyword = true → hasKeys = true) ∧
    (hasKeys = true → s.allowsKeyword = true)

def slots (mode : Mode) (n : Nat) (hasKeys : Bool) : Nat :=
  match mode with
  | .tagged => if hasKeys then n + 1 else n
  | .separate => n

def shortage (s : Overload) (required : Nat) : Bool :=
  decide (s.minimum + s.requiredKeyword.toNat < required)

-- Report a shortage exactly when one allowed call fails for either interpretation.
theorem correct (s : Overload) (required : Nat) :
    shortage s required = true ↔
      ∃ n keys, Allowed s n keys ∧ ∀ mode, slots mode n keys < required := by
  simp only [shortage, decide_eq_true_eq]
  constructor
  · intro h
    refine ⟨s.minimum, s.requiredKeyword, ⟨Nat.le_refl _, id, s.consistent⟩, ?_⟩
    intro mode
    cases mode <;> cases hk : s.requiredKeyword <;> simp [slots, hk] at * <;> omega
  · rintro ⟨n, keys, ⟨hn, hk, _⟩, h⟩
    have tagged := h .tagged
    cases he : s.requiredKeyword <;> cases keys <;> simp [slots, he] at * <;> omega

example : slots .tagged 0 true = 1 ∧ slots .separate 0 true = 0 := by decide

end Sigfactory.Forwarding

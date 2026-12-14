-- Positional call inclusion for one overload. Parameter extraction is external.
import Std

namespace Sigfactory

structure Shape where
  required : Nat
  optional : Nat
  rest : Bool
  trailing : Nat

-- Construct a call by choosing how many optional and rest slots to fill.
def Accepts (s : Shape) (n : Nat) : Prop :=
  ∃ used extra : Nat, used ≤ s.optional ∧
    (extra = 0 ∨ s.rest = true) ∧
    n = s.required + used + extra + s.trailing

def Compatible (s m : Shape) : Prop :=
  ∀ n, Accepts s n → Accepts m n

def lower (s : Shape) := s.required + s.trailing
def upper (s : Shape) := lower s + s.optional

theorem bounds (s : Shape) (n : Nat) :
    Accepts s n ↔ lower s ≤ n ∧ (s.rest = true ∨ n ≤ upper s) := by
  unfold Accepts upper lower
  constructor
  · rintro ⟨used, extra, h, he, hn⟩
    rcases he with he | he
    · exact ⟨by omega, Or.inr (by omega)⟩
    · exact ⟨by omega, Or.inl he⟩
  · rintro ⟨h, h'⟩
    rcases h' with hr | hu
    · exact ⟨0, n - s.required - s.trailing, by omega, Or.inr hr, by omega⟩
    · exact ⟨n - s.required - s.trailing, 0, by omega, Or.inl rfl, by omega⟩

-- Return the smallest positional count allowed by the signature but refused by Ruby.
def witness (s m : Shape) : Option Nat :=
  if lower s < lower m then some (lower s)
  else if m.rest then none
  else if s.rest || upper m < upper s then some (max (lower s) (upper m + 1))
  else none

theorem minimal {s m : Shape} {n : Nat} (h : witness s m = some n) :
    Accepts s n ∧ ¬ Accepts m n ∧ ∀ k < n, Accepts s k → Accepts m k := by
  simp only [bounds]
  unfold witness at h
  cases hs : s.rest <;> cases hm : m.rest <;>
    simp [hs, hm] at * <;>
      (repeat' split at h) <;> simp_all [upper] <;> (repeat' apply And.intro) <;> (try intro k) <;> omega

theorem correct (s m : Shape) : witness s m = none ↔ Compatible s m := by
  constructor
  · intro h n hn
    rw [bounds] at hn ⊢
    unfold witness at h
    cases hs : s.rest <;> cases hm : m.rest <;>
      simp [hs, hm] at * <;> (repeat' split at h) <;> simp_all <;> omega
  · intro h
    cases hw : witness s m with
    | none => rfl
    | some n =>
      obtain ⟨hs, hm, _⟩ := minimal hw
      exact False.elim (hm (h n hs))

end Sigfactory

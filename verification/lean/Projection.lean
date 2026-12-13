-- A Ruby method body selects one required positional argument. The RBS
-- signature uses a single type variable at a slot and as its result.
import Std

namespace Sigfactory.Projection

structure Selection where
  arity : Nat
  slot : Nat
  deriving Repr

-- A call has the arity promised by RBS. The type variable may denote
-- any set of values. Extra positions are irrelevant after bounds checks.
def Valid (body sig : Selection) : Prop :=
  body.arity = sig.arity ∧ body.slot < body.arity ∧ sig.slot < sig.arity ∧
    ∀ (V : Type) (args : Nat → V) (member : V → Prop),
      member (args sig.slot) → member (args body.slot)

def check (body sig : Selection) : Bool :=
  body.arity == sig.arity && body.slot < body.arity && body.slot == sig.slot

theorem correct (body sig : Selection) : check body sig = true ↔ Valid body sig := by
  simp only [check, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq]
  constructor
  · rintro ⟨⟨arity, bound⟩, same⟩
    refine ⟨arity, bound, by omega, ?_⟩
    intro V args member h
    rwa [same]
  · rintro ⟨arity, bound, _, preserves⟩
    exact ⟨⟨arity, bound⟩, preserves Nat id (· = sig.slot) rfl⟩

theorem identity {body sig : Selection} (ok : check body sig = true)
    {V : Type} (args : Nat → V) : args body.slot = args sig.slot :=
  ((correct body sig).mp ok).2.2.2 V args (· = args sig.slot) rfl

-- The argument indices themselves distinguish any two different projections.
theorem witness {body sig : Selection} (wrong : body.slot ≠ sig.slot) :
    ∃ args : Nat → Nat, args body.slot ≠ args sig.slot := ⟨id, wrong⟩

example : check ⟨2, 1⟩ ⟨2, 0⟩ = false := by decide
example : check ⟨1, 0⟩ ⟨2, 0⟩ = false := by decide
example : check ⟨1, 1⟩ ⟨1, 1⟩ = false := by decide

end Sigfactory.Projection

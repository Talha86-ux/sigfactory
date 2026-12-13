-- Unchanged positional forwarding through two parameter binders.
-- This says nothing about exceptions in either method body.
import Positionals

namespace Sigfactory.Delegates

def forward : Shape := ⟨0, 0, true, 0⟩

def Through (wrapper target : Shape) (n : Nat) :=
  Accepts wrapper n ∧ Accepts target n

theorem inclusion (s w t : Shape) :
    (∀ n, Accepts s n → Through w t n) ↔
      witness s w = none ∧ witness s t = none := by
  rw [correct, correct]
  exact ⟨fun h => ⟨fun n hn => (h n hn).1, fun n hn => (h n hn).2⟩,
         fun h n hn => ⟨h.1 n hn, h.2 n hn⟩⟩

theorem exactTarget (t : Shape) (n : Nat) :
    Through forward t n ↔ Accepts t n := by
  have hw : Accepts forward n := (bounds _ _).mpr ⟨Nat.zero_le n, Or.inl rfl⟩
  exact ⟨And.right, fun ht => ⟨hw, ht⟩⟩

theorem firstRejected {t : Shape} {n : Nat} (h : witness forward t = some n) :
    ¬ Through forward t n ∧ ∀ k < n, Through forward t k := by
  obtain ⟨_, bad, ok⟩ := minimal h
  refine ⟨fun hn => bad hn.2, fun k hk => ?_⟩
  have hw : Accepts forward k := (bounds _ _).mpr ⟨Nat.zero_le k, Or.inl rfl⟩
  exact ⟨hw, ok k hk hw⟩

end Sigfactory.Delegates

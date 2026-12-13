-- Finite call patterns. Each token identifies one receiver/method pair,
-- one leading argument, or an entire remaining argument tuple.
import Std
namespace Sigfactory.Commands

abbrev Pattern := Nat × Nat × Nat

def checked (a b : List Pattern) : Bool :=
  a.all (fun p => b.contains p) && b.all (fun p => a.contains p)

theorem exactPatterns (observed emitted : List Pattern) :
    checked observed emitted = true ↔ ∀ p, p ∈ observed ↔ p ∈ emitted := by
  simp only [checked, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem]
  constructor
  · rintro ⟨forward, backward⟩ p
    exact ⟨forward p, backward p⟩
  · intro h
    exact ⟨fun p => (h p).mp, fun p => (h p).mpr⟩

-- Joining parameter types independently can admit combinations that
-- were never observed, even when each argument was observed separately.
def independent (rows : List Pattern) (p : Pattern) : Prop :=
  (∃ b, (p.1, p.2.1, b) ∈ rows) ∧ (∃ a, (p.1, a, p.2.2) ∈ rows)

theorem mixed {rows : List Pattern} {m a b c d : Nat}
    (left : (m, a, b) ∈ rows) (right : (m, c, d) ∈ rows)
    (missing : (m, a, d) ∉ rows) :
    independent rows (m, a, d) ∧ (m, a, d) ∉ rows :=
  ⟨⟨⟨b, left⟩, ⟨c, right⟩⟩, missing⟩

end Sigfactory.Commands

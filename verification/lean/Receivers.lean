-- Explicit public method names on a finite set of candidate owners.
-- Applicability of overloads, dynamic dispatch and model identity are
-- separate obligations, outside this necessary-condition check.
import Std

namespace Sigfactory.Receivers

abbrev Owner := Nat × List Nat

def eligible (needs : List Nat) (owner : Owner) : Bool :=
  needs.all (fun n => owner.2.contains n)

def selectOwners (owners : List Owner) (needs : List Nat) : List Nat :=
  (owners.filter (eligible needs)).map Prod.fst

theorem exactCandidates (owners : List Owner) (needs : List Nat) (id : Nat) :
    id ∈ selectOwners owners needs ↔
      ∃ methods, (id, methods) ∈ owners ∧ ∀ n ∈ needs, n ∈ methods := by
  simp [selectOwners, eligible, List.mem_map, List.mem_filter]

theorem narrow (owners : List Owner) (before after : List Nat)
    (more : ∀ n ∈ before, n ∈ after) (id : Nat)
    (h : id ∈ selectOwners owners after) : id ∈ selectOwners owners before := by
  obtain ⟨methods, declared, covers⟩ := (exactCandidates _ _ _).mp h
  exact (exactCandidates _ _ _).mpr ⟨methods, declared, fun n hn => covers n (more n hn)⟩

example : selectOwners [(0, [1, 2]), (1, [1])] [1] = [0, 1] := by decide
example : selectOwners [(0, [1, 2]), (1, [1])] [1, 2] = [0] := by decide

end Sigfactory.Receivers

-- For one symbolic method key, use a single public observation and an
-- unambiguous source location. Integers encode digests and parameter lists.
import Std

namespace Sigfactory.Guard

structure Stamp where
  digest : Nat
  line : Nat
  parameters : Nat
  deriving DecidableEq

structure Observation where
  active : Bool
  stamp : Stamp
  deriving DecidableEq

def eligible (fresh unique : Bool) (source : Option Stamp)
    (live : List Observation) : Prop :=
  fresh = true ∧ unique = true ∧ ∃ s, source = some s ∧ live = [⟨true, s⟩]

def selectBranch (fresh unique : Bool) (source : Option Stamp)
    (live : List Observation) : Bool :=
  match source, live with
  | some s, [o] => fresh && unique && o.active && decide (s = o.stamp)
  | _, _ => false

theorem correct (fresh unique : Bool) (source : Option Stamp)
    (live : List Observation) :
    selectBranch fresh unique source live = true ↔ eligible fresh unique source live := by
  cases source with
  | none => simp [eligible, selectBranch]
  | some s =>
    cases live with
    | nil => simp [eligible, selectBranch]
    | cons o tail =>
      obtain ⟨active, stamp⟩ := o
      cases tail <;> cases active <;>
        simp [eligible, selectBranch, and_assoc]
      intro _ _
      exact eq_comm

theorem exclusive {a b : Stamp} {live : List Observation}
    (ha : eligible true true (some a) live)
    (hb : eligible true true (some b) live) : a = b := by
  simp [eligible] at ha hb
  rw [ha] at hb
  simpa using hb

-- Same file and parameters, different branch.
example : selectBranch true true (some ⟨1, 33, 0⟩) [⟨true, ⟨1, 37, 0⟩⟩] = false := by decide
end Sigfactory.Guard

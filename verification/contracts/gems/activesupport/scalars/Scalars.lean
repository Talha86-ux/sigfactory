import Std

namespace Sigfactory.Scalars

-- Bounds for String#[offset, length]. Negative offsets count from the end.
def slice (size : Nat) (offset length : Int) : Option Nat :=
  let start := if offset < 0 then size + offset else offset
  if start < 0 || start > size || length < 0 then none
  else some (min (size - start.toNat) length.toNat)

theorem zero_offset (size length : Nat) : slice size 0 length = some (min size length) := by
  simp [slice]

theorem index_one_counterexample : slice 0 1 1 = none := rfl

-- An overload `(offset, length) -> ::String` that the RBS writes for a
-- slice: it says the slice is a string, never nil, on a string of any size.
structure Prefix where
  offset : Int
  length : Int
  returnsString : Bool
  deriving DecidableEq

def prefixHolds (written : Prefix) : Bool :=
  written.returnsString && written.offset == 0 && decide (0 ≤ written.length)

-- The checker of one run: the written overloads are the lengths that the
-- read of the application found, in order, and each one holds.
def checkPrefixes (seen : List Int) (written : List Prefix) : Bool :=
  written.map (·.length) == seen && written.all prefixHolds

theorem prefixHolds_sound (written : Prefix) (h : prefixHolds written = true) (size : Nat) :
    (slice size written.offset written.length).isSome := by
  simp only [prefixHolds, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
  have offset : written.offset = 0 := h.1.2
  have length : 0 ≤ written.length := h.2
  simp [slice, offset]
  omega

-- Reading a slot twice allows intervening mutation. A local snapshot
-- retains its value even when an intervening call clears the slot.
def afterGuard (initial : Option Nat) (clears snapshot : Bool) : Option Nat :=
  match initial with
  | none => none
  | some n => if clears && !snapshot then none else some n

theorem snapshot_preserves (n : Nat) (clears : Bool) :
    afterGuard (some n) clears true = some n := by simp [afterGuard]

theorem read_again_counterexample : afterGuard (some 3) true false = none := rfl

def clamp (value : Int) (lower upper : Option Int) : Option Int :=
  match lower, upper with
  | some l, some u => if l > u then none else some (min (max value l) u)
  | some l, none => some (max value l)
  | none, some u => some (min value u)
  | none, none => some value

theorem clamp_raises_iff (value : Int) (lower upper : Option Int) :
    clamp value lower upper = none ↔
      ∃ l u, lower = some l ∧ upper = some u ∧ l > u := by
  cases lower <;> cases upper <;> simp [clamp]

theorem clamp_without_upper (value lower : Int) :
    clamp value (some lower) none = some (max value lower) := by simp [clamp]

end Sigfactory.Scalars

open Sigfactory.Scalars

def main : IO Unit := do
  for size in [0, 1, 2, 4] do
    for offset in ([-5, -1, 0, 1, 4, 5] : List Int) do
      for length in ([-1, 0, 1, 3, 40] : List Int) do
        IO.println s!"slice {size} {offset} {length} {(slice size offset length).map toString |>.getD "nil"}"
  for clears in [false, true] do
    for snapshot in [false, true] do
      IO.println s!"guard {clears} {snapshot} {(afterGuard (some 3) clears snapshot).map toString |>.getD "nil"}"
  let bounds : List (Option Int) := [none, some (-2), some 0, some 3]
  let formatBound := fun (bound : Option Int) => (bound.map toString).getD "nil"
  for value in ([-4, 0, 1, 5] : List Int) do
    for lower in bounds do
      for upper in bounds do
        IO.println s!"clamp {value} {formatBound lower} {formatBound upper} {((clamp value lower upper).map toString).getD "raised"}"

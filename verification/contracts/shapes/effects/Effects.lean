-- What a command that ends in an Action Cable broadcast returns: the
-- subscribers when no guard stops it and a subscriber listens, and nil
-- otherwise. The effects contract types such a command from this.
import Std

namespace Sigfactory.Effects

-- Normal exits of a chain of methods ending in a test transport.
-- A guard can abandon the command with nil at any layer.
inductive Result where
  | absent | subscribers
  deriving DecidableEq

def run : List Bool → Bool → Result
  | [], subscribed => if subscribed then .subscribers else .absent
  | stop :: rest, subscribed => if stop then .absent else run rest subscribed

theorem array_iff (guards : List Bool) (subscribed : Bool) :
    run guards subscribed = .subscribers ↔ subscribed = true ∧ true ∉ guards := by
  induction guards with
  | nil => cases subscribed <;> simp [run]
  | cons stop rest ih => cases stop <;> simp [run, ih]

theorem no_subscribers (guards : List Bool) : run guards false = .absent := by
  induction guards with
  | nil => rfl
  | cons stop rest ih => cases stop <;> simp [run, ih]

end Sigfactory.Effects

open Sigfactory.Effects

def main : IO Unit := do
  for adapter in ["inline", "async", "test"] do
    for early in [false, true] do
      for suppressed in [false, true] do
        for subscribed in [false, true] do
          let result := run [early, suppressed] subscribed
          let expected := if result == .absent then "nil" else "array"
          IO.println s!"{adapter} {early} {suppressed} {subscribed} {expected}"

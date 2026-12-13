-- One ordinary instance variable and its reader, observed after construction.
import Projection

namespace Sigfactory.Constructor
open Sigfactory.Projection

structure State (V : Type) where
  stored : V
  replacement : Option V

inductive Event (V : Type) where
  | write (field : String) (value : V)
  | overrideReader (value : V)

variable {V : Type}

def step (field : String) (s : State V) : Event V → State V
  | .write name v => if name = field then { s with stored := v } else s
  | .overrideReader v => { s with replacement := some v }

def stable (field : String) : List (Event V) → Prop
  | [] => True
  | .write name _ :: rest => name ≠ field ∧ stable field rest
  | .overrideReader _ :: _ => False

def read (field : String) (initial : V) (events : List (Event V)) : V :=
  let final := events.foldl (step field) ⟨initial, none⟩
  final.replacement.getD final.stored

theorem unchanged (field : String) (initial : V) (events : List (Event V))
    (h : stable field events) : read field initial events = initial := by
  induction events with
  | nil => rfl
  | cons event rest ih =>
    cases event with
    | overrideReader => contradiction
    | write name value =>
      obtain ⟨other, tail⟩ := h
      simpa [read, step, other] using ih tail

-- The slot is the argument stored in the field read by the selected reader.
def Preserves (body sig : Selection) : Prop :=
  body.arity = sig.arity ∧ body.slot < body.arity ∧
  ∀ (W : Type) (field : String) (args : Nat → W) (events : List (Event W)),
    stable field events → read field (args body.slot) events = args sig.slot

theorem verified (body sig : Selection) (ok : check body sig = true) :
    Preserves body sig := by
  obtain ⟨arity, bound, _⟩ := (correct body sig).mp ok
  refine ⟨arity, bound, ?_⟩
  intro W field args events h
  rw [unchanged field _ events h]
  exact Sigfactory.Projection.identity ok args

-- Absence of the optional positional argument differs from a supplied nil.
theorem omitted (field : String) (fallback : V) (events : List (Event V))
    (h : stable field events) :
    read field ((none : Option V).getD fallback) events = fallback :=
  unchanged field fallback events h

theorem supplied (field : String) (fallback x : V) (events : List (Event V))
    (h : stable field events) :
    read field ((some x).getD fallback) events = x :=
  unchanged field x events h

example : read "x" 1 [.write "x" 2] ≠ 1 := by decide
example : read "x" 1 [.overrideReader 2] ≠ 1 := by decide
example : read "x" ((some (none : Option Nat)).getD (some 1)) [] = none := rfl

end Sigfactory.Constructor

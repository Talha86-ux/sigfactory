import LiteralMethod

namespace Sigfactory.DependencyTuple

open Sigfactory.LiteralMethod

inductive Item where
  | slot (index : Nat)
  | constant (kind : Kind)
  deriving DecidableEq

structure Shape where
  arity : Nat
  items : List Item
  deriving DecidableEq

def inBounds (arity : Nat) : Item → Bool
  | .slot index => index < arity
  | .constant _ => true

def check (source signature : Shape) : Bool :=
  decide (source = signature) && source.items.all (inBounds source.arity)

def read {Value : Type} (args : Nat → Value) (literal : Kind → Value) : Item → Value
  | .slot index => args index
  | .constant kind => literal kind

def evaluate {Value : Type} (shape : Shape) (args : Nat → Value) (literal : Kind → Value) : List Value :=
  shape.items.map (read args literal)

theorem verified (source signature : Shape) (h : check source signature = true) :
    source.arity = signature.arity ∧
      ∀ (Value : Type) (args : Nat → Value) (literal : Kind → Value),
        evaluate source args literal = evaluate signature args literal := by
  have eq : source = signature := by
    simp [check] at h
    exact h.1
  subst signature
  exact ⟨rfl, fun _ _ _ => rfl⟩

theorem swap_counterexample :
    evaluate ⟨2, [.slot 1, .slot 0, .slot 0]⟩ id (fun _ => 0) ≠
    evaluate ⟨2, [.slot 0, .slot 1, .slot 0]⟩ id (fun _ => 0) := by decide

end Sigfactory.DependencyTuple

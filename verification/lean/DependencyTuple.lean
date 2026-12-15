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

theorem swap_counterexample :
    evaluate ⟨2, [.slot 1, .slot 0, .slot 0]⟩ id (fun _ => 0) ≠
    evaluate ⟨2, [.slot 0, .slot 1, .slot 0]⟩ id (fun _ => 0) := by decide

end Sigfactory.DependencyTuple

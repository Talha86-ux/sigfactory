import DependencyTuple

namespace Sigfactory.DependencyRecord

open Sigfactory.DependencyTuple
open Sigfactory.LiteralMethod

structure Shape where
  arity : Nat
  fields : List (String × Item)
  deriving DecidableEq

def check (source signature : Shape) : Bool :=
  decide (source = signature) &&
    decide (source.fields.map Prod.fst).Nodup &&
    source.fields.all (fun field => inBounds source.arity field.2)

def evaluate {Value : Type} (shape : Shape) (args : Nat → Value) (literal : Kind → Value) :
    List (String × Value) :=
  shape.fields.map (fun (key, item) => (key, read args literal item))

theorem verified (source signature : Shape) (h : check source signature = true) :
    source.arity = signature.arity ∧
      ∀ (Value : Type) (args : Nat → Value) (literal : Kind → Value),
        evaluate source args literal = evaluate signature args literal := by
  have eq : source = signature := by
    simp [check] at h
    exact h.1.1
  subst signature
  exact ⟨rfl, fun _ _ _ => rfl⟩

theorem changed_key_rejected :
    check ⟨0, [("label", .constant .string)]⟩ ⟨0, [("name", .constant .string)]⟩ = false := by decide

theorem duplicate_keys_rejected :
    check ⟨0, [("labels", .constant .string), ("labels", .constant .nil)]⟩
          ⟨0, [("labels", .constant .string), ("labels", .constant .nil)]⟩ = false := by decide

end Sigfactory.DependencyRecord

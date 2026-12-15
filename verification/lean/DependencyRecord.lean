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

theorem changed_key_rejected :
    check ⟨0, [("label", .constant .string)]⟩ ⟨0, [("name", .constant .string)]⟩ = false := by decide

theorem duplicate_keys_rejected :
    check ⟨0, [("labels", .constant .string), ("labels", .constant .nil)]⟩
          ⟨0, [("labels", .constant .string), ("labels", .constant .nil)]⟩ = false := by decide

end Sigfactory.DependencyRecord

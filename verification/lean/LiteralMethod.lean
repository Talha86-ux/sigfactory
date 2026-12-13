import Std

namespace Sigfactory.LiteralMethod

inductive Kind where
  | string | integer | float | symbol | nil | yes | no | bool
  deriving DecidableEq, Repr

def compatible (observed declared : Kind) : Bool :=
  observed == declared || (declared == .bool && (observed == .yes || observed == .no))

def run {Arg : Type} (minimum maximum : Nat) (result : Kind) (args : List Arg) : Option Kind :=
  if minimum ≤ args.length ∧ args.length ≤ maximum then some result else none

theorem correct_arity {Arg : Type} (minimum maximum : Nat) (result : Kind) (args : List Arg) :
    run minimum maximum result args = some result ↔ minimum ≤ args.length ∧ args.length ≤ maximum := by
  simp [run]

theorem accepts {Arg : Type} (minimum maximum : Nat) (result declared : Kind)
    (ok : compatible result declared = true) (args : List Arg)
    (length : minimum ≤ args.length ∧ args.length ≤ maximum) :
    ∃ actual, run minimum maximum result args = some actual ∧ compatible actual declared = true :=
  ⟨result, (correct_arity minimum maximum result args).mpr length, ok⟩

theorem accepts_same_length {Arg : Type} (minimum maximum : Nat) (result : Kind)
    (left right : List Arg) (h : left.length = right.length) :
    run minimum maximum result left = run minimum maximum result right := by simp [run, h]

theorem making_optional_required_changes_contract (result : Kind) :
    run 0 1 result ([] : List Unit) = some result ∧ run 1 1 result ([] : List Unit) = none := by
  simp [run]

structure Keywords where
  required : List String
  optional : List String

def acceptsKeywords (shape : Keywords) (given : List String) : Bool :=
  shape.required.all given.contains &&
    given.all (fun k => (shape.required ++ shape.optional).contains k)

def invoke {Arg : Type} (minimum maximum : Nat) (shape : Keywords) (result : Kind)
    (args : List Arg) (keys : List String) : Option Kind :=
  if acceptsKeywords shape keys then run minimum maximum result args else none

theorem accepts_call {Arg : Type} (minimum maximum : Nat) (shape : Keywords) (result declared : Kind)
    (kind : compatible result declared = true) (args : List Arg) (keys : List String)
    (length : minimum ≤ args.length ∧ args.length ≤ maximum) (named : acceptsKeywords shape keys = true) :
    ∃ actual, invoke minimum maximum shape result args keys = some actual ∧ compatible actual declared = true := by
  simpa [invoke, named] using accepts minimum maximum result declared kind args length

theorem changing_keyword_name_breaks_call (result : Kind) :
    invoke 0 0 ⟨["old"], []⟩ result ([] : List Unit) ["old"] = some result ∧
    invoke 0 0 ⟨["new"], []⟩ result ([] : List Unit) ["old"] = none := by
  constructor <;> rfl

end Sigfactory.LiteralMethod

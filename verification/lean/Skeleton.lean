-- The positional arity of a method that the app's source defines, and
-- the RBS skeleton that declares it with untyped slots: required ones,
-- then optional ones, then an optional rest. A call with n positionals
-- is accepted by one exactly when it is accepted by the other.
import Std

namespace Sigfactory.Skeleton

def rubyAccepts (required optional : Nat) (rest : Bool) (n : Nat) : Bool :=
  required ≤ n && (rest || n ≤ required + optional)

inductive Slot where
  | required | optional | rest
  deriving DecidableEq

def slots (required optional : Nat) (rest : Bool) : List Slot :=
  List.replicate required .required ++ List.replicate optional .optional ++ (if rest then [.rest] else [])

def rbsAccepts (declared : List Slot) (n : Nat) : Bool :=
  let required := declared.count .required
  let optional := declared.count .optional
  required ≤ n && (declared.contains .rest || n ≤ required + optional)

theorem skeleton_arity (required optional : Nat) (rest : Bool) (n : Nat) :
    rbsAccepts (slots required optional rest) n = rubyAccepts required optional rest n := by
  cases rest <;> simp [rbsAccepts, rubyAccepts, slots, List.count_replicate]

end Sigfactory.Skeleton

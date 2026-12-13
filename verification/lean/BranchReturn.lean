import LiteralMethod

namespace Sigfactory.BranchReturn

open Sigfactory.LiteralMethod

inductive Tree where
  | value (kind : Kind)
  | choose (test : Nat) (yes no : Tree)

def run (choices : Nat → Bool) : Tree → Kind
  | .value kind => kind
  | .choose test yes no => if choices test then run choices yes else run choices no

def leaves : Tree → List Kind
  | .value kind => [kind]
  | .choose _ yes no => leaves yes ++ leaves no

theorem result_is_leaf (choices : Nat → Bool) (tree : Tree) : run choices tree ∈ leaves tree := by
  induction tree with
  | value kind => simp [run, leaves]
  | choose test yes no ihYes ihNo =>
    simp only [run, leaves, List.mem_append]
    split
    · exact Or.inl ihYes
    · exact Or.inr ihNo

def covers (allowed : List Kind) (result : Kind) : Bool :=
  allowed.any (compatible result)

theorem result_covered (tree : Tree) (allowed : List Kind)
    (verified : (leaves tree).all (covers allowed) = true) (choices : Nat → Bool) :
    covers allowed (run choices tree) = true :=
  (List.all_eq_true.mp verified) _ (result_is_leaf choices tree)

theorem false_override_fits_boolean : covers [.bool] .no = true := rfl

theorem missing_else_is_nil : run (fun _ => false) (.choose 0 (.value .string) (.value .nil)) = .nil := rfl

end Sigfactory.BranchReturn

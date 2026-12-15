/- Compare the public positional arguments of the loaded method with the
   required and optional arguments written in RBS. Results stay untyped. -/
namespace Sigfactory.PageCaching

def accepts (low high : Nat) (arms : List (Nat × Nat)) : Bool :=
  match arms with
  | [(required, optional)] => decide (low = required ∧ high = required + optional)
  | _ => false

theorem same_calls (low high n : Nat) (arms : List (Nat × Nat))
    (h : accepts low high arms = true) :
    (low ≤ n ∧ n ≤ high) ↔
      ∃ arm ∈ arms, arm.1 ≤ n ∧ n ≤ arm.1 + arm.2 := by
  match arms with
  | [] => simp [accepts] at h
  | [(_, _)] =>
    simp [accepts] at h
    simp [h.1, h.2]
  | _ :: _ :: _ => simp [accepts] at h

end Sigfactory.PageCaching

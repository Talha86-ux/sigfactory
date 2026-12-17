-- The value of a Ruby indexed assignment on a normal return. The
-- expression evaluates its right side once, then invokes the writer.
namespace Sigfactory.IndexWrite

inductive Form where
  | assign
  | explicitCall
  | safeCall
  | multiple
  deriving DecidableEq

inductive Value where
  | string (text : String)
  | other

def inferString (form : Form) (rhs : Value) : Bool :=
  match form, rhs with
  | .assign, .string _ => true
  | _, _ => false

-- An explicit writer's result is independent of the argument. Other
-- syntactic forms are outside this rule and may return any value.
def result (form : Form) (rhs returned : Value) : Value :=
  match form with
  | .assign => rhs
  | _ => returned

theorem exact (form : Form) (rhs : Value) :
    inferString form rhs = true ↔
      ∀ returned, ∃ text, result form rhs returned = .string text := by
  cases form <;> cases rhs <;> simp [inferString, result]
  all_goals refine ⟨Value.other, ?_⟩; simp

theorem once {State : Type} (s : State) (eval : State → Value × State)
    (write : Value → State → Option (Value × State))
    (ok : inferString .assign (eval s).1 = true)
    (out : Value) (final : State)
    (normal : (let (rhs, next) := eval s
               (write rhs next).map fun (_, ended) => (rhs, ended)) = some (out, final)) :
    ∃ text, out = .string text := by
  cases h : eval s with
  | mk rhs next =>
    rw [h] at normal ok
    cases w : write rhs next with
    | none => simp [w] at normal
    | some pair =>
      simp [w] at normal
      rw [← normal.1]
      exact (exact .assign rhs).mp ok pair.1

end Sigfactory.IndexWrite

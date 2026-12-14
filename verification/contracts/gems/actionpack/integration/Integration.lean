-- What the requests and assertions of an integration test return: a
-- request the status, a response assertion true, and a selection the
-- matched nodes, or nil for a selection of no body.
import Std

namespace Sigfactory.Integration

inductive Kind where
  | integer | success | nil | nodes
  deriving DecidableEq

inductive Operation where
  | request | responseAssertion | selection
  deriving DecidableEq

def result (op : Operation) (selector : String) (count : Option Int) : Kind :=
  match op with
  | .request => .integer
  | .responseAssertion => .success
  | .selection => if selector == "body" && count == some 0 then .nil else .nodes

def covers (op : Operation) (kinds : List Kind) : Bool :=
  match op with
  | .request => kinds == [.integer]
  | .responseAssertion => kinds == [.success]
  | .selection => kinds.contains .nil && kinds.contains .nodes && kinds.length == 2

theorem modeled_results_admitted (op : Operation) (kinds : List Kind)
    (accepted : covers op kinds = true) (selector : String) (count : Option Int) :
    kinds.contains (result op selector count) = true := by
  cases op with
  | request =>
    simp [covers] at accepted
    simp [result, accepted]
  | responseAssertion =>
    simp [covers] at accepted
    simp [result, accepted]
  | selection =>
    simp only [covers, Bool.and_eq_true, beq_iff_eq] at accepted
    have hNil := accepted.1.1
    have hNodes := accepted.1.2
    simp only [result]
    split <;> assumption

theorem zero_body_selection_is_nil : result .selection "body" (some 0) = .nil := rfl
theorem zero_match_selection_can_return_nodes : result .selection "span" (some 0) = .nodes := rfl

end Sigfactory.Integration

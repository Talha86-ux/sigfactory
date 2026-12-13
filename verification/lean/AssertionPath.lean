-- A finite chain of unconditional tail calls. An earlier statement can
-- fail, but cannot return normally from the enclosing method on its own.
import Std

namespace Sigfactory.AssertionPath

inductive Body where
  | literal (value : Bool)
  | call (callee : Body)

def result : Body → Bool
  | .literal v => v
  | .call callee => result callee

inductive Execution : Body → Option Bool → Prop where
  | abort (b : Body) : Execution b none
  | done (v : Bool) : Execution (.literal v) (some v)
  | tail {b : Body} {out : Option Bool} : Execution b out → Execution (.call b) out

theorem normal {b : Body} {v : Bool} (h : Execution b (some v)) : v = result b := by
  induction b with
  | literal value => cases h; rfl
  | call callee ih =>
    cases h with
    | tail h => exact ih h

theorem attainable (b : Body) : Execution b (some (result b)) := by
  induction b with
  | literal value => exact .done _
  | call callee ih => exact .tail ih

inductive AssertionOutcome where
  | passed | matchData | raised
  deriving DecidableEq

def checkAssertion (entry : AssertionOutcome × AssertionOutcome × AssertionOutcome) : Bool :=
  entry.1 != .raised && entry.2.1 == .raised && entry.1 == entry.2.2

theorem match_data_is_not_boolean : checkAssertion (.matchData, .raised, .passed) = false := by decide

def assertCount (expected actual : Nat) : AssertionOutcome :=
  if expected == actual then .passed else .raised

def capturedCount (before after : Nat) : Nat := after - before

theorem delta_does_not_count_prior_messages (prior sent : Nat) :
    capturedCount prior (prior + sent) = sent := by
  simp [capturedCount]

end Sigfactory.AssertionPath

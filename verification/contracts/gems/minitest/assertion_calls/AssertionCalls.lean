-- What an assertion of a test does: it gives back a value when it passes,
-- and raises when it fails. A written return type is right when it is the
-- value of a pass, and the run saw a failure raise.
import Std

namespace Sigfactory.AssertionCalls

inductive Outcome where
  | passed | matchData | raised
  deriving DecidableEq

/-- What the assertion gave when it passed, when it failed, and what its
written return type stands for. -/
def checkAssertion (entry : Outcome × Outcome × Outcome) : Bool :=
  entry.1 != .raised && entry.2.1 == .raised && entry.1 == entry.2.2

/-- An assertion that gives MatchData is not written as one that gives true. -/
theorem match_data_is_not_boolean : checkAssertion (.matchData, .raised, .passed) = false := by decide

/-- For every row: the checker accepts exactly a pass that gives a value,
a failure that raises, and a written type that is the value of the pass. -/
theorem accepts_iff (pass fail written : Outcome) :
    checkAssertion (pass, fail, written) = true ↔ pass ≠ .raised ∧ fail = .raised ∧ written = pass := by
  cases pass <;> cases fail <;> cases written <;> decide

end Sigfactory.AssertionCalls

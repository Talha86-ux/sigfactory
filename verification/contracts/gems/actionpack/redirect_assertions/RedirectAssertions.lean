-- What `assert_redirected_to` decides: the destination must match, and the
-- status must be the one asked for, or, when none is asked for, a status
-- from 300 to 399.
import Std

namespace Sigfactory.RedirectAssertions

def statusMatches (actual : Nat) (expected : Option Nat) : Bool :=
  match expected with
  | none => decide (300 ≤ actual ∧ actual < 400)
  | some code => actual == code

def assertion (status : Nat) (expected : Option Nat) (locationMatches : Bool) : Bool :=
  locationMatches && statusMatches status expected

theorem default_assertion_requires_redirection (status : Nat) (matched : Bool)
    (success : assertion status none matched = true) : 300 ≤ status ∧ status < 400 := by
  simp [assertion, statusMatches] at success
  exact success.2

/-- A redirect can assign 200, and the default check refuses it. -/
theorem default_assertion_refuses_success :
    assertion 200 none true = false := by decide

/-- The checker of one observed response: with a matching destination, the
    assertion with no status passed exactly when `default` says so, and the
    assertion with the response's own status passed. -/
def checkAssertion (status : Nat) (default : Bool) : Bool :=
  assertion status none true == default && assertion status (some status) true

theorem accepted_default_is_redirection (status : Nat)
    (h : checkAssertion status true = true) : 300 ≤ status ∧ status < 400 := by
  simp [checkAssertion] at h
  exact default_assertion_requires_redirection status true h.1

end Sigfactory.RedirectAssertions

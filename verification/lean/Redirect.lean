import Std

namespace Sigfactory.Redirect

structure Response where
  status : Nat
  location : String
  body : String
  deriving DecidableEq

def redirect (performed : Bool) (target : String) (status : Nat) : Option (Nat × Response) :=
  if performed then none else some (status, ⟨status, target, ""⟩)

def statusMatches (actual : Nat) (expected : Option Nat) : Bool :=
  match expected with
  | none => decide (300 ≤ actual ∧ actual < 400)
  | some code => actual == code

def assertion (status : Nat) (expected : Option Nat) (locationMatches : Bool) : Bool :=
  locationMatches && statusMatches status expected

theorem normal_return_sets_status (performed : Bool) (location : String) (status : Nat)
    (code : Nat) (response : Response)
    (outcome : redirect performed location status = some (code, response)) :
    code = response.status ∧ response.location = location ∧ response.body = "" := by
  cases performed <;> simp [redirect] at outcome
  rcases outcome with ⟨rfl, rfl⟩
  exact ⟨rfl, rfl, rfl⟩

theorem no_second_redirect (location : String) (status : Nat) :
    redirect true location status = none := rfl

theorem default_assertion_requires_redirection (status : Nat) (matched : Bool)
    (success : assertion status none matched = true) : 300 ≤ status ∧ status < 400 := by
  simp [assertion, statusMatches] at success
  exact success.2

theorem successful_assignment_need_not_pass_default_assertion :
    (redirect false "/records" 200).isSome = true ∧ assertion 200 none true = false := by decide

/-- The flash types Action Controller adds itself. -/
def defaultFlashTypes : List String := ["alert", "notice"]

/-- The option keys a redirect hands on to the response, once the flash took its own. -/
def responseKeys (flashTypes : List String) (keys : List String) : List String :=
  keys.filter fun key => !(flashTypes.contains key) && key != "flash"

theorem flash_keys_never_reach_response (flashTypes keys : List String) (key : String)
    (member : key ∈ responseKeys flashTypes keys) : key ∉ flashTypes ∧ key ≠ "flash" := by
  simp [responseKeys] at member
  exact ⟨by simpa using member.2.1, member.2.2⟩

/-- A symbol destination is that route's url helper, and only when the draw
    named the route with no required parts. A symbol Rails would send to a
    helper that needs arguments is left out, so it is refused here too. -/
def namedUrl (routes : List String) (name : String) : Option String :=
  if routes.contains name then some (name ++ "_url") else none

theorem known_symbol_is_its_url_helper :
    namedUrl ["root"] "root" = some "root_url" := by decide

theorem unknown_symbol_is_refused :
    namedUrl ["root"] "missing" = none := by decide

theorem required_route_is_not_a_symbol_destination :
    namedUrl ["root"] "user" = none := by decide

end Sigfactory.Redirect

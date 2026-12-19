/- What a controller's redirect_to, redirect_back_or_to, and head give
   when they return, for every application.

   redirect_to raises before its end or ends with `self.status =
   proposed_status`, and an assignment gives the value assigned. The
   status comes from _extract_redirect_to_status: 302 when no option
   names one, else what Rack::Utils.status_code gives for the option. A
   Symbol is looked up in Rack's tables and raises when neither holds it;
   any other value answers its own to_i. The flash's redirect_to, the
   instrumented one (through the block whose value
   ActiveSupport::Notifications.instrument gives back), and
   redirect_back_or_to each run code that may raise and then give what
   the redirect_to they call gave. head raises or ends with true.

   So a returning redirect gives an Integer exactly when to_i gives an
   Integer for every status value that reaches it: `to_i_gives_an_integer`
   is a hypothesis of the theorem, and `a_to_i_of_its_own_breaks_it` shows
   it cannot be dropped. Ruby decodes the observations of one run. -/
namespace Sigfactory.ControllerResults

/-- A Ruby value, as far as these methods tell values apart. A Symbol
    is a number for its name, which keeps String equality, and the
    choice it brings, out of the proofs. -/
inductive Value where
  | integer (code : Int)
  | symbol (name : Nat)
  | true_
  /-- Any other value: a String, nil, a Float, an object of the app's. -/
  | other (id : Nat)
  deriving DecidableEq

/-- How a call ends: it returns a value, or it raises. -/
inductive Outcome where
  | returns (value : Value)
  | raises
  deriving DecidableEq

/-- A call that returns gives an Integer. -/
def integerWhenReturns : Outcome → Bool
  | .returns (.integer _) => true
  | .returns _ => false
  | .raises => true

/-- Rack::Utils.status_code. `toI` is what a value's to_i does. -/
def statusCode (table obsolete : List (Nat × Int)) (toI : Value → Outcome) : Value → Outcome
  | .symbol name =>
    match table.lookup name with
    | some code => .returns (.integer code)
    | none =>
      match obsolete.lookup name with
      | some code => .returns (.integer code)
      | none => .raises
  | value => toI value

/-- ActionDispatch::Response.rack_status_code: one Symbol may be renamed
    to another first, and Rack answers the result. -/
def rackStatusCode (rename : Nat → Nat) (table obsolete : List (Nat × Int))
    (toI : Value → Outcome) : Value → Outcome
  | .symbol name => statusCode table obsolete toI (.symbol (rename name))
  | value => statusCode table obsolete toI value

/-- Where _extract_redirect_to_status finds the status. -/
inductive StatusOption where
  | inOptions (value : Value)
  | inResponseOptions (value : Value)
  | absent

def extractStatus (code : Value → Outcome) : StatusOption → Outcome
  | .inOptions value => code value
  | .inResponseOptions value => code value
  | .absent => .returns (.integer 302)

/-- Action Pack's redirect_to: `stops` is whether a statement before the
    assignment raises (nil options, a double render, an unsafe location). -/
def redirectTo (stops : Bool) (proposed : Outcome) : Outcome :=
  if stops then .raises else proposed

/-- A method that runs code which may raise (`stops`) and then gives
    what the method it calls gave. -/
def forward (stops : Bool) (inner : Outcome) : Outcome :=
  if stops then .raises else inner

/-- Forwarders around a call, outermost first. -/
def forwards : List Bool → Outcome → Outcome
  | [], inner => inner
  | stops :: rest, inner => forward stops (forwards rest inner)

/-- Action Pack's head. -/
def head (stops : Bool) : Outcome :=
  if stops then .raises else .returns .true_

theorem forwards_give_the_inner_result (chain : List Bool) (inner : Outcome) (value : Value)
    (h : forwards chain inner = .returns value) : inner = .returns value := by
  induction chain with
  | nil => exact h
  | cons stops rest ih =>
    cases stops <;> simp [forwards, forward] at h
    exact ih h

theorem status_code_gives_an_integer (table obsolete : List (Nat × Int)) (toI : Value → Outcome)
    (to_i_gives_an_integer : ∀ value, integerWhenReturns (toI value) = true) (value : Value) :
    integerWhenReturns (statusCode table obsolete toI value) = true := by
  cases value with
  | symbol name =>
    simp only [statusCode]
    cases table.lookup name with
    | some code => rfl
    | none => cases obsolete.lookup name <;> rfl
  | integer code => exact to_i_gives_an_integer _
  | true_ => exact to_i_gives_an_integer _
  | other id => exact to_i_gives_an_integer _

theorem rack_status_code_gives_an_integer (rename : Nat → Nat) (table obsolete : List (Nat × Int))
    (toI : Value → Outcome) (to_i_gives_an_integer : ∀ value, integerWhenReturns (toI value) = true)
    (value : Value) : integerWhenReturns (rackStatusCode rename table obsolete toI value) = true := by
  cases value <;> simp only [rackStatusCode] <;>
    exact status_code_gives_an_integer table obsolete toI to_i_gives_an_integer _

/-- Every redirect that returns, through any forwarders, gives an Integer. -/
theorem redirect_gives_an_integer (chain : List Bool) (stops : Bool) (rename : Nat → Nat)
    (table obsolete : List (Nat × Int)) (toI : Value → Outcome)
    (to_i_gives_an_integer : ∀ value, integerWhenReturns (toI value) = true) (option : StatusOption) :
    integerWhenReturns
      (forwards chain (redirectTo stops (extractStatus (rackStatusCode rename table obsolete toI) option))) = true := by
  cases h : forwards chain (redirectTo stops (extractStatus (rackStatusCode rename table obsolete toI) option)) with
  | raises => rfl
  | returns value =>
    have inner := forwards_give_the_inner_result chain _ value h
    have proposed : extractStatus (rackStatusCode rename table obsolete toI) option = .returns value := by
      cases stops <;> simp [redirectTo] at inner
      exact inner
    rw [← proposed]
    cases option with
    | absent => rfl
    | inOptions v => exact rack_status_code_gives_an_integer rename table obsolete toI to_i_gives_an_integer v
    | inResponseOptions v => exact rack_status_code_gives_an_integer rename table obsolete toI to_i_gives_an_integer v

/-- The redirect gives the status it assigned. -/
theorem redirect_gives_what_it_assigned (stops : Bool) (proposed : Outcome) (value : Value)
    (h : redirectTo stops proposed = .returns value) : proposed = .returns value := by
  cases stops <;> simp [redirectTo] at h
  exact h

theorem head_gives_true (stops : Bool) (value : Value) (h : head stops = .returns value) :
    value = .true_ := by
  cases stops <;> simp [head] at h
  exact h.symm

/-- A status object whose own to_i gives another value makes the
    redirect give that value, so the hypothesis is needed. -/
theorem a_to_i_of_its_own_breaks_it :
    integerWhenReturns
      (redirectTo false (extractStatus (rackStatusCode id [] [] (fun _ => .returns (.other 1))) (.inOptions (.other 0))))
      = false := by decide

/-- What the conformance saw on one run: each redirect gave the status
    it set, an Integer; each head gave true; and a redirect with no
    status gave the default the model gives. -/
def agrees (redirects : List (Value × Int)) (heads : List Value) (plain : Value) : Bool :=
  redirects.all (fun row => decide (row.1 = .integer row.2)) &&
    heads.all (fun given => decide (given = .true_)) &&
    decide (extractStatus (fun _ => .raises) .absent = .returns plain)

theorem agrees_sound (redirects : List (Value × Int)) (heads : List Value) (plain : Value)
    (h : agrees redirects heads plain = true) :
    (∀ row ∈ redirects, row.1 = .integer row.2) ∧ (∀ given ∈ heads, given = .true_) ∧ plain = .integer 302 := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  obtain ⟨⟨r, hd⟩, p⟩ := h
  refine ⟨r, hd, ?_⟩
  simp [extractStatus] at p
  exact p.symm

end Sigfactory.ControllerResults

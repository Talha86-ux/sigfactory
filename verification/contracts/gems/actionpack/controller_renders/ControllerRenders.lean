/- What a controller's render gives when it returns, for every
   application.

   Abstract Controller's render raises before its end or ends with
   `self.response_body = rendered_body`, and an assignment gives the
   value assigned. rendered_body is what render_to_body made: a
   renderer's value, else Action View's body, else the value of plain:,
   html:, or body:, else " ", each step taken with Ruby's `||`, which
   passes over nil and false. Action Controller's render and the
   instrumented one run code that may raise and then give what the
   render they call gave.

   So a returning render gives a String exactly when each of the three
   sources is a String or passes (nil or false): `sources_allowed` is the
   hypothesis that the contract's assumptions stand for, and
   `a_stream_breaks_it` and `a_body_of_another_value_breaks_it` show that
   it cannot be dropped. Ruby decodes the observations of one run. -/
namespace Sigfactory.ControllerRenders

/-- A Ruby value, as far as render tells values apart. A String is a
    number for its text, which keeps String equality out of the proofs. -/
inductive Value where
  | string (text : Nat)
  | nil_
  | false_
  /-- The streaming body that render gives for stream: true. -/
  | stream
  /-- Any other value: an Integer, a Hash, an object of the app's. -/
  | other (id : Nat)
  deriving DecidableEq

/-- How a call ends: it returns a value, or it raises. -/
inductive Outcome where
  | returns (value : Value)
  | raises
  deriving DecidableEq

def truthy : Value → Bool
  | .nil_ => false
  | .false_ => false
  | _ => true

/-- Ruby's `left || right`. -/
def orElse (left right : Value) : Value :=
  if truthy left then left else right

def isString : Value → Bool
  | .string _ => true
  | _ => false

/-- A source that is a String, or that `||` passes over. -/
def allowed (value : Value) : Bool := isString value || !truthy value

/-- The one-space body render_to_body ends with. -/
def space : Value := .string 0

/-- ActionController::Renderers#render_to_body over
    ActionController::Rendering#render_to_body: `renderer || (view ||
    priorities || " ")`. -/
def renderToBody (renderer view priorities : Value) : Value :=
  orElse renderer (orElse (orElse view priorities) space)

/-- Abstract Controller's render: `stops` is whether a statement before
    the assignment raises. -/
def render (stops : Bool) (body : Value) : Outcome :=
  if stops then .raises else .returns body

/-- A method that runs code which may raise (`stops`) and then gives
    what the method it calls gave. -/
def forward (stops : Bool) (inner : Outcome) : Outcome :=
  if stops then .raises else inner

/-- Forwarders around a call, outermost first. -/
def forwards : List Bool → Outcome → Outcome
  | [], inner => inner
  | stops :: rest, inner => forward stops (forwards rest inner)

def stringWhenReturns : Outcome → Bool
  | .returns value => isString value
  | .raises => true

theorem forwards_give_the_inner_result (chain : List Bool) (inner : Outcome) (value : Value)
    (h : forwards chain inner = .returns value) : inner = .returns value := by
  induction chain with
  | nil => exact h
  | cons stops rest ih =>
    cases stops <;> simp [forwards, forward] at h
    exact ih h

theorem or_else_string (left right : Value) (hl : allowed left = true) (hr : isString right = true) :
    isString (orElse left right) = true := by
  cases left <;> simp_all [allowed, orElse, truthy, isString]

theorem or_else_allowed (left right : Value) (hl : allowed left = true) (hr : allowed right = true) :
    allowed (orElse left right) = true := by
  cases left <;> simp_all [allowed, orElse, truthy, isString]

theorem render_to_body_gives_a_string (renderer view priorities : Value)
    (sources_allowed : allowed renderer = true ∧ allowed view = true ∧ allowed priorities = true) :
    isString (renderToBody renderer view priorities) = true := by
  obtain ⟨hr, hv, hp⟩ := sources_allowed
  exact or_else_string _ _ hr (or_else_string _ space (or_else_allowed _ _ hv hp) rfl)

/-- Every render that returns, through any forwarders, gives a String. -/
theorem render_gives_a_string (chain : List Bool) (stops : Bool) (renderer view priorities : Value)
    (sources_allowed : allowed renderer = true ∧ allowed view = true ∧ allowed priorities = true) :
    stringWhenReturns (forwards chain (render stops (renderToBody renderer view priorities))) = true := by
  cases h : forwards chain (render stops (renderToBody renderer view priorities)) with
  | raises => rfl
  | returns value =>
    have inner := forwards_give_the_inner_result chain _ value h
    cases stops <;> simp [render] at inner
    simp only [stringWhenReturns, ← inner]
    exact render_to_body_gives_a_string renderer view priorities sources_allowed

/-- A render gives the body it assigned. -/
theorem render_gives_what_it_assigned (stops : Bool) (body value : Value)
    (h : render stops body = .returns value) : value = body := by
  cases stops <;> simp [render] at h
  exact h.symm

/-- stream: true makes Action View's step give a streaming body. -/
theorem a_stream_breaks_it : isString (renderToBody .nil_ .stream .nil_) = false := by decide

/-- body: with a value that is not a String gives that value. -/
theorem a_body_of_another_value_breaks_it : isString (renderToBody .nil_ .nil_ (.other 1)) = false := by
  decide

/-- The class of a value the conformance saw. Active Support's
    SafeBuffer is a subclass of String. -/
inductive Seen where
  | string
  | safeBuffer
  | other
  deriving DecidableEq

def stringClass : Seen → Bool
  | .string => true
  | .safeBuffer => true
  | .other => false

/-- What the conformance saw on one run: each render gave a String that
    is the response's body. -/
def agrees (rows : List (Seen × Bool)) : Bool :=
  rows.all fun row => stringClass row.1 && row.2

theorem agrees_sound (rows : List (Seen × Bool)) (h : agrees rows = true) :
    ∀ row ∈ rows, stringClass row.1 = true ∧ row.2 = true := by
  simpa [agrees, List.all_eq_true, Bool.and_eq_true] using h

end Sigfactory.ControllerRenders

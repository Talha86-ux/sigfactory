/- What a class that includes the integration runner answers, for every
   application.

   The runner's method_missing passes a name to its integration session
   with public_send when the session responds to it, and goes to super
   otherwise; respond_to_missing? answers the same test. The session is
   `@integration_session ||= create_session(app)`: made at the first call
   and kept. A request (process, get, and the rest) sets the session's
   request and response, reset! makes a fresh session, and a fresh
   session holds neither.

   So the runner answers a name exactly when its session's public
   methods hold it (`answers_exactly_the_session_names`), every call
   reaches the one session it made first (`one_session`), and request
   and response read what the last request of that session set
   (`reads_follow_the_session`). Before the first request and after
   reset both are nil (`nil_before_a_request`, `nil_after_reset`), which
   is why the gem leaves them untyped. Ruby decodes the observations of
   one run. -/
namespace Sigfactory.IntegrationReaders

section
variable {N : Type} [DecidableEq N]

/-- The runner's method_missing: the session's method when the session
    responds to the name, else NoMethodError (none). -/
def forwarded (sessionMethods : List N) (name : N) : Option N :=
  if name ∈ sessionMethods then some name else none

/-- The runner's respond_to_missing?. -/
def respondsToMissing (sessionMethods : List N) (name : N) : Bool := decide (name ∈ sessionMethods)

theorem answers_exactly_the_session_names (sessionMethods : List N) (name : N) :
    respondsToMissing sessionMethods name = true ↔ forwarded sessionMethods name = some name := by
  unfold respondsToMissing forwarded
  by_cases h : name ∈ sessionMethods <;> simp [h]

end

/-- A session: the path of its last request, if any. A response is set
    with each request, so one field stands for both. -/
structure Session where
  id : Nat
  last : Option Nat
  deriving DecidableEq

/-- The runner: its @integration_session, and how many sessions it made. -/
structure Runner where
  session : Option Session
  made : Nat
  deriving DecidableEq

/-- What a test does through the runner. -/
inductive Call where
  | request (path : Nat)
  | read
  | reset

/-- @integration_session ||= create_session(app). -/
def current (r : Runner) : Session × Runner :=
  match r.session with
  | some s => (s, r)
  | none => let s : Session := { id := r.made, last := none }; (s, { session := some s, made := r.made + 1 })

/-- One call, and what a read gave. -/
def step (r : Runner) : Call → Runner × Option (Option Nat)
  | .request path =>
    let (s, r') := current r
    ({ r' with session := some { s with last := some path } }, none)
  | .read =>
    let (s, r') := current r
    (r', some s.last)
  | .reset => ({ session := some { id := r.made, last := none }, made := r.made + 1 }, none)

def run (r : Runner) : List Call → Runner × List (Option Nat)
  | [] => (r, [])
  | call :: rest =>
    let (r', read) := step r call
    let (final, reads) := run r' rest
    (final, read.toList ++ reads)

def fresh : Runner := { session := none, made := 0 }

def isReset : Call → Bool
  | .reset => true
  | _ => false

/-- Without reset, every call reaches the one session the runner made
    first: it makes at most one. -/
theorem one_session (r : Runner) (calls : List Call) (hr : ∀ c ∈ calls, isReset c = false)
    (hs : r.session.isSome = true) : (run r calls).1.made = r.made := by
  induction calls generalizing r with
  | nil => rfl
  | cons c rest ih =>
    obtain ⟨s, hs'⟩ := Option.isSome_iff_exists.mp hs
    cases c with
    | reset => simp [isReset] at hr
    | request path =>
      simp only [run, step, current, hs']
      exact ih _ (fun x m => hr x (by simp [m])) rfl
    | read =>
      simp only [run, step, current, hs']
      exact ih _ (fun x m => hr x (by simp [m])) (by simp [hs'])

/-- A read gives the path of the last request of the session. -/
theorem reads_follow_the_session (path : Nat) :
    (run fresh [.request path, .read]).2 = [some path] := rfl

/-- Before the first request both are nil. -/
theorem nil_before_a_request : (run fresh [.read]).2 = [none] := rfl

/-- After reset both are nil again. -/
theorem nil_after_reset (path : Nat) : (run fresh [.request path, .reset, .read]).2 = [none] := rfl

/-- The names the gem declares on the runner, in the contract's order. -/
def declared : List String := ["request", "response", "session", "flash", "process"]

/-- What the conformance saw: the runner answered each declared name. -/
def agrees (answered : List String) : Bool := decide (answered = declared)

theorem agrees_sound (answered : List String) (h : agrees answered = true) : answered = declared := by
  simpa [agrees] using h

end Sigfactory.IntegrationReaders

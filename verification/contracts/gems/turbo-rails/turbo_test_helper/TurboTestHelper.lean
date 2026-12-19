/- When Turbo's engine gives ActiveSupport::TestCase the broadcast
   assertions, for every application.

   The engine holds one include of `Turbo::Broadcastable::TestHelper`,
   inside an initializer, inside the load hook of Action Cable, inside
   the load hook of the test case, under `if defined?(ActiveJob)`, which
   the contract reads from the locked engine. `ActiveSupport::TestCase`
   runs the load hooks of its name on itself, and the helper is a concern
   whose included block includes `ActionCable::TestHelper` in the class.

   The model takes the conditions around the include as a list, and
   whether each holds in a run. The include runs exactly when every
   condition holds (`includes_iff_every_condition`), so with the
   initializer and the test case's hook run by any booted test suite,
   it rests on the two the contract assumes: Action Cable loaded, and
   Active Job defined (`the_two_assumptions_decide_it`). Once it runs,
   the test case's ancestors hold the cable assertions
   (`the_cable_assertions_come_with_it`). The cases the assertions give
   are decided by the cable assertions' model, over what Turbo's helper
   gave in this run. -/
namespace Sigfactory.TurboTestHelper

/-- What stands around the engine's include. -/
inductive Condition where
  | initializer | onLoadCable | onLoadTestCase | activeJob
  deriving DecidableEq, Repr

/-- The conditions the contract reads, outermost first. -/
def runs : List Condition := [.initializer, .onLoadCable, .onLoadTestCase, .activeJob]

def includes (conditions : List Condition) (holds : Condition → Bool) : Bool := conditions.all holds

theorem includes_iff_every_condition (conditions : List Condition) (holds : Condition → Bool) :
    includes conditions holds = true ↔ ∀ c ∈ conditions, holds c = true := by
  simp [includes]

theorem the_two_assumptions_decide_it (holds : Condition → Bool)
    (booted : holds .initializer = true ∧ holds .onLoadTestCase = true) :
    includes runs holds = (holds .onLoadCable && holds .activeJob) := by
  simp [includes, runs, booted.1, booted.2]

/-- The modules a class holds after it includes a concern whose included
    block includes `inner`: the concern, then `inner`. -/
def ancestorsAfter (concern inner : M) (ancestors : List M) : List M := concern :: inner :: ancestors

theorem the_cable_assertions_come_with_it (concern inner : M) (ancestors : List M) :
    inner ∈ ancestorsAfter concern inner ancestors := by
  simp [ancestorsAfter]

/-- The checker `certify` asks about one run, beside the cable
    assertions' checker of each case: every case the cable assertions
    name was run through Turbo's helper. -/
def agrees (named seen : List String) : Bool := !named.isEmpty && named.all seen.contains

theorem agrees_sound (named seen : List String) (h : agrees named seen = true) : ∀ name ∈ named, name ∈ seen := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  exact h.2

end Sigfactory.TurboTestHelper

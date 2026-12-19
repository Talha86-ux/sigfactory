/- A class call that names a mailer action, for every application.

   ActionMailer::Base's method_missing on the class builds a
   MessageDelivery of the method's name and its arguments when
   action_methods holds the name, and goes to super otherwise, which
   raises NoMethodError; respond_to_missing? answers the same test.
   action_methods is the class's public instance methods less the
   internal ones. A MessageDelivery keeps the class, the action, and the
   arguments, and when the message is asked for it calls the mailer's
   process with that action and those arguments.

   So a class call returns a delivery exactly when the name is a public
   action, and that delivery runs the instance action with the arguments
   the class call got (`delivery_runs_the_action`): the class method
   forwards to the instance one, which is what `forwards` records. Ruby
   decodes the observations of one run. -/
namespace Sigfactory.MailerActions

/-- What MessageDelivery.new keeps. `N` names methods, `A` is the
    arguments of a call. -/
structure Delivery (N A : Type) where
  action : N
  args : A

/-- How a class call ends. -/
inductive ClassCall (N A : Type) where
  | delivery (made : Delivery N A)
  | noMethod

section
variable {N A : Type} [DecidableEq N]

/-- action_methods: the public instance methods less the internal ones. -/
def actionMethods (publicMethods internal : List N) : List N := publicMethods.filter (fun name => name ∉ internal)

/-- The class's method_missing. -/
def methodMissing (actions : List N) (name : N) (args : A) : ClassCall N A :=
  if name ∈ actions then .delivery ⟨name, args⟩ else .noMethod

/-- The class's respond_to_missing?. -/
def respondToMissing (actions : List N) (name : N) : Bool := decide (name ∈ actions)

/-- What processed_mailer runs: mailer.process @action, *@args. -/
def processed (made : Delivery N A) : N × A := (made.action, made.args)

/-- A delivery the class call made runs the instance action it named,
    with the arguments it got, and that action is public and not internal. -/
theorem delivery_runs_the_action (publicMethods internal : List N) (name : N) (args : A) (made : Delivery N A)
    (h : methodMissing (actionMethods publicMethods internal) name args = .delivery made) :
    processed made = (name, args) ∧ name ∈ publicMethods ∧ name ∉ internal := by
  unfold methodMissing at h
  split at h
  · rename_i mem
    cases h
    simp only [actionMethods, List.mem_filter, decide_eq_true_eq] at mem
    exact ⟨rfl, mem⟩
  · cases h

/-- respond_to? on the class answers true exactly for the names a class
    call turns into a delivery. -/
theorem responds_exactly_when_it_delivers (actions : List N) (name : N) (args : A) :
    respondToMissing actions name = true ↔ methodMissing actions name args ≠ .noMethod := by
  unfold respondToMissing methodMissing
  by_cases h : name ∈ actions <;> simp [h]

/-- A private method, which public_instance_methods leaves out, is no
    class call. -/
theorem a_private_method_is_no_class_call (publicMethods internal : List N) (name : N) (args : A)
    (h : name ∉ publicMethods) : methodMissing (actionMethods publicMethods internal) name args = .noMethod := by
  simp [methodMissing, actionMethods, h]

end

/-- The class of what the class call gave, as the conformance saw it. -/
inductive Seen where
  | messageDelivery
  | other
  deriving DecidableEq

/-- What the conformance saw: the class call gave a MessageDelivery. -/
def agrees (seen : Seen) : Bool := decide (seen = .messageDelivery)

theorem agrees_sound (seen : Seen) (h : agrees seen = true) : seen = .messageDelivery := by
  simpa [agrees] using h

end Sigfactory.MailerActions

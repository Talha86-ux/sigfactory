/- The message a mailer's mail and message give, for every application.

   initialize writes Mail.new to @_message, and Mail.new gives
   Message.new. message reads @_message. mail fills the message and
   gives message on each of its two ends. process runs the action, and
   after an action that never called mail it writes a NullMail to
   @_message. message= writes whatever it is given.

   So while a mailer has not finished its one process, every read of
   message, and so every mail, gives the Mail::Message that initialize
   made, provided that the code calls neither message= nor process a
   second time (`allowed`): `message_is_the_made_one`. The theorems
   `message_writer_breaks_it` and `a_second_process_breaks_it` show
   that neither part of the provision can be dropped, and
   `after_process_it_may_be_null` that a read after process ends is not
   covered. Ruby decodes the observations of one run. -/
namespace Sigfactory.MailerMail

/-- The class of what @_message holds. -/
inductive Msg where
  | mailMessage
  | nullMail
  | other
  deriving DecidableEq

/-- What an action does with its mailer: a call of mail, which gives
    message, or a read of message. -/
inductive Inner where
  | callMail
  | read

/-- What the code does with a mailer: process runs an action, and
    message= writes a value. -/
inductive Event where
  | process (action : List Inner)
  | setMessage (value : Msg)

structure State where
  msg : Msg
  processes : Nat

/-- A mailer that initialize made: @_message = Mail.new. -/
def made : State := { msg := .mailMessage, processes := 0 }

/-- What each step of an action gives (mail and message both give
    message), and whether the action called mail. -/
def action (s : State) : List Inner → List Msg × Bool
  | [] => ([], false)
  | .callMail :: rest => (s.msg :: (action s rest).1, true)
  | .read :: rest => (s.msg :: (action s rest).1, (action s rest).2)

/-- The state after each event, and what every action's mail and message
    gave. process writes a NullMail after an action that never called mail. -/
def run (s : State) : List Event → State × List Msg
  | [] => (s, [])
  | .process steps :: rest =>
    let (gave, called) := action s steps
    let after := { msg := if called then s.msg else .nullMail, processes := s.processes + 1 }
    (run after rest).map id (gave ++ ·)
  | .setMessage value :: rest => run { s with msg := value } rest

def isSet : Event → Bool
  | .setMessage _ => true
  | _ => false

def isProcess : Event → Bool
  | .process _ => true
  | _ => false

theorem action_gives_the_message (s : State) (steps : List Inner) : ∀ m ∈ (action s steps).1, m = s.msg := by
  induction steps with
  | nil => simp [action]
  | cons step rest ih => cases step <;> simpa [action] using ih

theorem gives_the_made_one (s : State) (events : List Event) (hs : s.processes = 0 → s.msg = .mailMessage)
    (hset : ∀ e ∈ events, isSet e = false) (hp : s.processes + events.countP isProcess ≤ 1) :
    ∀ m ∈ (run s events).2, m = .mailMessage := by
  induction events generalizing s with
  | nil => simp [run]
  | cons e rest ih =>
    cases e with
    | setMessage value => simp [isSet] at hset
    | process steps =>
      simp only [List.countP_cons, isProcess, ite_true] at hp
      have zero : s.processes = 0 := by omega
      intro m mem
      simp only [run, Prod.map, List.mem_append] at mem
      rcases mem with inside | later
      · rw [action_gives_the_message s steps m inside, hs zero]
      · exact ih _ (fun h => by simp at h) (fun x mx => hset x (by simp [mx])) (by simp; omega) m later

/-- No message= call, and at most one process. -/
def allowed (events : List Event) : Prop :=
  (∀ e ∈ events, isSet e = false) ∧ events.countP isProcess ≤ 1

/-- Every mail and message an action of the mailer runs gives the
    Mail::Message that initialize made. -/
theorem message_is_the_made_one (events : List Event) (h : allowed events) :
    ∀ m ∈ (run made events).2, m = .mailMessage :=
  gives_the_made_one made events (fun _ => rfl) h.1 (by simpa [made] using h.2)

/-- A message= before the action makes message give that value. -/
theorem message_writer_breaks_it :
    (run made [.setMessage .other, .process [.read]]).2 = [.other] := rfl

/-- A second process after an action that never called mail reads the
    NullMail. -/
theorem a_second_process_breaks_it :
    (run made [.process [], .process [.read]]).2 = [.nullMail] := rfl

/-- After process ends without mail, @_message holds a NullMail. -/
theorem after_process_it_may_be_null : (run made [.process []]).1.msg = .nullMail := rfl

/-- What the conformance saw: the class of what mail, message inside an
    action, and Mail.new gave, each the class of the made message. -/
def agrees (seen : List Msg) : Bool :=
  !seen.isEmpty && seen.all (fun m => decide (m = made.msg))

theorem agrees_sound (seen : List Msg) (h : agrees seen = true) : ∀ m ∈ seen, m = .mailMessage := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact h.2

end Sigfactory.MailerMail

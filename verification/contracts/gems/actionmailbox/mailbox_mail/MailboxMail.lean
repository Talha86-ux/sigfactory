/- The inbound email and the mail of a mailbox, for every application.

   A mailbox's initialize writes the inbound email it was made with to
   @inbound_email, and inbound_email reads it. The mailbox's mail is a
   delegate line that calls mail on the inbound email, which is
   `@mail ||= Mail.from_source(source)`, and Mail.from_source is Mail.new
   of the source's text, which gives Message.new whatever the text is.

   So a mailbox that Action Mailbox made with an inbound email answers
   inbound_email with that InboundEmail, and every call of mail, the
   first and each one after, gives a Mail::Message, provided that
   nothing else writes @mail of the inbound email (`mail_is_a_message`).
   `a_write_of_mail_breaks_it` and `a_mailbox_of_another_value_breaks_it`
   show that the provision and the way the mailbox is made cannot be
   dropped. Ruby decodes the observations of one run. -/
namespace Sigfactory.MailboxMail

/-- The class of a value, as far as the contract tells them apart. -/
inductive Obj where
  | inboundEmail
  | message
  | nil_
  | other
  deriving DecidableEq

def truthy : Obj → Bool
  | .nil_ => false
  | _ => true

/-- Mail.from_source: Mail.new of any text gives a Message. -/
def fromSource : Obj := .message

/-- What the code does with an inbound email's @mail. -/
inductive Event where
  | mail
  | writeMail (value : Obj)

/-- What each call of mail gave, from the value @mail starts with. -/
def run (memo : Obj) : List Event → List Obj
  | [] => []
  | .mail :: rest =>
    let given := if truthy memo then memo else fromSource
    given :: run given rest
  | .writeMail value :: rest => run value rest

def isWrite : Event → Bool
  | .writeMail _ => true
  | .mail => false

/-- A mailbox: initialize writes what it was made with. -/
structure Mailbox where
  inboundEmail : Obj

/-- The mailbox's mail: the inbound email's mail, from a fresh record
    whose @mail is nil. -/
def mailboxMail (box : Mailbox) (events : List Event) : List Obj :=
  if box.inboundEmail = .inboundEmail then run .nil_ events else [.other]

theorem run_gives_messages (memo : Obj) (events : List Event) (hm : memo = .nil_ ∨ memo = .message)
    (hw : ∀ e ∈ events, isWrite e = false) : ∀ given ∈ run memo events, given = .message := by
  induction events generalizing memo with
  | nil => simp [run]
  | cons e rest ih =>
    cases e with
    | writeMail value => simp [isWrite] at hw
    | mail =>
      have next : (if truthy memo then memo else fromSource) = .message := by
        rcases hm with h | h <;> simp [h, truthy, fromSource]
      intro given mem
      simp only [run, List.mem_cons] at mem
      rcases mem with h | h
      · rw [h, next]
      · rw [next] at h
        exact ih .message (Or.inr rfl) (fun x mx => hw x (by simp [mx])) given h

/-- A mailbox made with an inbound email answers inbound_email with it,
    and every call of its mail gives a Mail::Message. -/
theorem mail_is_a_message (events : List Event) (hw : ∀ e ∈ events, isWrite e = false) :
    (Mailbox.mk .inboundEmail).inboundEmail = .inboundEmail ∧
      ∀ given ∈ mailboxMail (Mailbox.mk .inboundEmail) events, given = .message := by
  refine ⟨rfl, ?_⟩
  simp only [mailboxMail, ite_true]
  exact run_gives_messages .nil_ events (Or.inl rfl) hw

/-- A write of @mail before a call makes mail give that value. -/
theorem a_write_of_mail_breaks_it : run .nil_ [.writeMail .other, .mail] = [.other] := rfl

/-- A mailbox made with new on another value holds that value. -/
theorem a_mailbox_of_another_value_breaks_it : (Mailbox.mk .other).inboundEmail ≠ .inboundEmail := by decide

/-- What the conformance saw: inbound_email, then the classes of what
    mail and each method under it gave. -/
def agrees (inbound : Obj) (mails : List Obj) : Bool :=
  decide (inbound = .inboundEmail) && !mails.isEmpty && mails.all (fun given => decide (given = fromSource))

theorem agrees_sound (inbound : Obj) (mails : List Obj) (h : agrees inbound mails = true) :
    inbound = .inboundEmail ∧ ∀ given ∈ mails, given = .message := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact ⟨h.1.1, fun g m => h.2 g m⟩

end Sigfactory.MailboxMail

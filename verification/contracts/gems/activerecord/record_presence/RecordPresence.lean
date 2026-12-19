/- What ActiveRecord::Core#present? and #blank? give, for every
   application.

   Each reviewed body is one literal: `present?` is `true` and `blank?`
   is `false`. Neither reads an attribute, asks whether the record was
   saved, or calls a method, so whatever the record holds, `present?`
   gives true and `blank?` gives false (`present_is_true`,
   `blank_is_false`), and they never agree (`opposite`). Ruby decodes the
   observations and the written signatures of one run. -/
namespace Sigfactory.RecordPresence

section
variable {Rec : Type}

/-- `present?`: the literal true, whatever the record holds. -/
def present (_record : Rec) : Bool := true

/-- `blank?`: the literal false, whatever the record holds. -/
def blank (_record : Rec) : Bool := false

theorem present_is_true (record : Rec) : present record = true := rfl
theorem blank_is_false (record : Rec) : blank record = false := rfl
theorem opposite (record : Rec) : present record = !blank record := rfl

end

/-- What the run saw and wrote: the two calls gave true and false, and
    the written signatures return the literal types `true` and `false`. -/
def agrees (gave : List Bool) (written : List String) : Bool :=
  decide (gave = [present (), blank ()]) && decide (written = ["true", "false"])

theorem agrees_sound (gave : List Bool) (written : List String) (h : agrees gave written = true) :
    gave = [true, false] ∧ written = ["true", "false"] := by
  simp only [agrees, Bool.and_eq_true, decide_eq_true_eq] at h
  exact h

end Sigfactory.RecordPresence

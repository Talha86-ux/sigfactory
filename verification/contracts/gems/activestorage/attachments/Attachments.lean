-- What `has_one_attached` and `has_many_attached` give, for every
-- application.
--
-- The generated reader always builds an `Attached::One` or
-- `Attached::Many` and keeps it on the record, so the reader is never
-- nil. `One#attached?` is whether that attachment is present;
-- `Many#attached?` is whether any attachment is there.
namespace Sigfactory.Attachments

/-- Which proxy a macro's reader returns. -/
inductive Proxy where
  | one
  | many
  deriving DecidableEq, Repr

/-- The reader of each macro: the proxy of that macro, never a missing
    value. -/
def reader : Proxy → Proxy := id

theorem reader_is_never_missing (kind : Proxy) : reader kind = kind :=
  rfl

theorem one_reader_is_one : reader .one = .one :=
  rfl

theorem many_reader_is_many : reader .many = .many :=
  rfl

/-- `One#attached?`: true only when the attachment is present. -/
def attachedOne (present : Bool) : Bool :=
  present

/-- `Many#attached?`: true only when the attachments are not empty. -/
def attachedMany (any : Bool) : Bool :=
  any

theorem one_attached_is_presence (present : Bool) :
    attachedOne present = present :=
  rfl

theorem many_attached_is_any (any : Bool) :
    attachedMany any = any :=
  rfl

theorem empty_one_is_not_attached : attachedOne false = false :=
  rfl

theorem empty_many_is_not_attached : attachedMany false = false :=
  rfl

/-- One observation of the two readers and of `attached?`. -/
structure Observed where
  oneIsOne : Bool
  manyIsMany : Bool
  oneMissing : Bool
  manyMissing : Bool
  emptyOne : Bool
  emptyMany : Bool
  filledOne : Bool
  filledMany : Bool
  deriving DecidableEq, Repr

/-- The checker of what the conformance saw: each reader is its proxy
    and not nil, `attached?` is false with nothing attached and true
    after an attach. -/
def agrees (row : Observed) : Bool :=
  row.oneIsOne && row.manyIsMany &&
    !row.oneMissing && !row.manyMissing &&
    !row.emptyOne && !row.emptyMany &&
    row.filledOne && row.filledMany

theorem accepted_observation_matches_the_model (row : Observed) (h : agrees row = true) :
    row.oneIsOne = true ∧ row.manyIsMany = true ∧
      row.oneMissing = false ∧ row.manyMissing = false ∧
      row.emptyOne = false ∧ row.emptyMany = false ∧
      row.filledOne = true ∧ row.filledMany = true := by
  simp only [agrees, Bool.and_eq_true, Bool.not_eq_true'] at h
  exact ⟨h.1.1.1.1.1.1.1, h.1.1.1.1.1.1.2, h.1.1.1.1.1.2, h.1.1.1.1.2, h.1.1.1.2, h.1.1.2, h.1.2, h.2⟩

theorem a_nil_reader_is_refused :
    agrees ⟨true, true, true, false, false, false, true, true⟩ = false := by
  decide

theorem a_false_attach_is_refused :
    agrees ⟨true, true, false, false, false, false, false, true⟩ = false := by
  decide

end Sigfactory.Attachments

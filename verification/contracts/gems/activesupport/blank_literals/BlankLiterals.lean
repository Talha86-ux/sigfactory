/- What blank? and present? give on nil, false, and true, for every
   application.

   Each of the six bodies is one literal and reads nothing, not even
   self: NilClass's and FalseClass's blank? are `true` and present?
   `false`, TrueClass's blank? is `false` and present? `true`. So each
   gives its literal whatever the receiver (`blank_is_its_literal`,
   `present_is_its_literal`), present? is the negation of blank?
   (`present_is_not_blank`), and only true is present
   (`only_true_is_present`). Ruby decodes what the conformance saw and
   the written returns of one run. -/
namespace Sigfactory.BlankLiterals

/-- The three classes the contract types. -/
inductive Owner where
  | nil | false | true
  deriving DecidableEq, Repr

/-- The two literal bodies of an owner: blank? then present?. -/
def bodies : Owner → Bool × Bool
  | .nil => (Bool.true, Bool.false)
  | .false => (Bool.true, Bool.false)
  | .true => (Bool.false, Bool.true)

/-- blank? on a receiver of the owner: the receiver is not read. -/
def blank (owner : Owner) (_receiver : α) : Bool := (bodies owner).1

/-- present? on a receiver of the owner. -/
def present (owner : Owner) (_receiver : α) : Bool := (bodies owner).2

theorem blank_is_its_literal (owner : Owner) (a b : α) : blank owner a = blank owner b := rfl

theorem present_is_its_literal (owner : Owner) (a b : α) : present owner a = present owner b := rfl

theorem present_is_not_blank (owner : Owner) (receiver : α) :
    present owner receiver = !blank owner receiver := by
  cases owner <;> rfl

theorem only_true_is_present (owner : Owner) (receiver : α) :
    present owner receiver = Bool.true ↔ owner = .true := by
  cases owner <;> simp [present, bodies]

/-- The RBS literal type of a Bool. -/
def literal : Bool → String
  | Bool.true => "true"
  | Bool.false => "false"

/-- The checker `certify` asks about one run: for each owner, what
    blank? and present? gave, and the returns written for them. Every
    owner is there, and each row holds its two bodies. -/
def agrees (rows : List (Owner × (Bool × Bool) × (String × String))) : Bool :=
  [Owner.nil, Owner.false, Owner.true].all (fun owner => rows.any (fun row => row.1 == owner)) &&
    rows.all (fun (owner, gave, written) =>
      gave == bodies owner && written == (literal (bodies owner).1, literal (bodies owner).2))

theorem agrees_sound (rows : List (Owner × (Bool × Bool) × (String × String))) (h : agrees rows = Bool.true) :
    ∀ row ∈ rows, row.2.1 = bodies row.1 ∧ row.2.2 = (literal (bodies row.1).1, literal (bodies row.1).2) := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true] at h
  intro row mem
  have := h.2 row mem
  simp only [beq_iff_eq] at this
  exact this

end Sigfactory.BlankLiterals

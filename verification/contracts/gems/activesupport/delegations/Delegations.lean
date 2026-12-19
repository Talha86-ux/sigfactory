/- What a method that a delegate line makes gives, for every
   application.

   `Delegation.generate` writes, for each name, a method that reads the
   target once and calls the name on it with the same arguments and
   block. With allow_nil it calls the name only when the target is not
   nil or nil answers the name, and gives nil else; without it, it calls
   the name, and a nil target that does not answer it raises
   `DelegationError`.

   The model keeps the target as none for nil, and nil's own method of
   the name as none where nil does not answer it. A target that is not
   nil gives what its method gives (`a_target_gives_its_method`), a nil
   target with allow_nil gives nil unless nil answers the name
   (`allow_nil_gives_nil`), a nil target without it raises unless nil
   answers the name (`no_allow_nil_raises`), and where nil answers the
   name the delegate gives what nil's method gives
   (`nil_answers_for_itself`). So the delegate's type is the target's
   method's, with nil only for allow_nil and a target that can be nil.
   Ruby decodes what the conformance saw. -/
namespace Sigfactory.Delegations

variable {T A R N : Type}

/-- How a delegate call ends: what the target's method gave, what nil's
    own method gave, nil, or a raise. -/
inductive Gives (R N : Type) : Type where
  | target (value : R)
  | nils (value : N)
  | nil
  | raises

/-- The delegate: `target` is none for nil, `nilsOwn` is nil's method of
    the name, none where nil does not answer it. -/
def delegate (allowNil : Bool) (method : T → A → R) (nilsOwn : Option (A → N)) (target : Option T) (args : A) :
    Gives R N :=
  match target, nilsOwn with
  | some found, _ => .target (method found args)
  | none, some own => .nils (own args)
  | none, none => if allowNil then .nil else .raises

theorem a_target_gives_its_method (allowNil : Bool) (method : T → A → R) (nilsOwn : Option (A → N))
    (found : T) (args : A) : delegate allowNil method nilsOwn (some found) args = .target (method found args) := rfl

theorem allow_nil_gives_nil (method : T → A → R) (args : A) :
    delegate true method (none : Option (A → N)) none args = .nil := rfl

theorem no_allow_nil_raises (method : T → A → R) (args : A) :
    delegate false method (none : Option (A → N)) none args = .raises := rfl

theorem nil_answers_for_itself (allowNil : Bool) (method : T → A → R) (own : A → N) (args : A) :
    delegate allowNil method (some own) none args = .nils (own args) := rfl

/-- Without allow_nil, and with a nil that does not answer the name, the
    delegate never gives nil. -/
theorem no_allow_nil_never_gives_nil (method : T → A → R) (target : Option T) (args : A) :
    delegate false method (none : Option (A → N)) target args ≠ .nil := by
  cases target <;> simp [delegate]

/-- The kinds of delegate the conformance calls. -/
inductive Seen where
  | toMethod | toVariable | argumentsAndABlock | prefixed | allowNilGivesNil | noAllowNilRaises
  | nilAnswers | calledOnce | other
  deriving DecidableEq, Repr

def kinds : List Seen :=
  [.toMethod, .toVariable, .argumentsAndABlock, .prefixed, .allowNilGivesNil, .noAllowNilRaises, .nilAnswers, .calledOnce]

/-- The checker `certify` asks about one run: each kind the model
    speaks of was seen to hold, and no kind outside the model was seen. -/
def agrees (seen : List (Seen × Bool)) : Bool :=
  kinds.all (fun kind => seen.contains (kind, true)) && seen.all (fun (kind, same) => kind != .other && same)

theorem agrees_sound (seen : List (Seen × Bool)) (h : agrees seen = true) :
    (∀ kind ∈ kinds, (kind, true) ∈ seen) ∧ ∀ row ∈ seen, row.1 ≠ .other ∧ row.2 = true := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  refine ⟨h.1, fun row mem => ?_⟩
  have := h.2 row mem
  simp only [bne_iff_ne, ne_eq] at this
  exact this

end Sigfactory.Delegations

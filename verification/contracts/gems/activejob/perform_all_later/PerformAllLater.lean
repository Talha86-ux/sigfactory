namespace Sigfactory.PerformAllLater

/-! `ActiveJob.perform_all_later`, for every application.

The locked body flattens its arguments, groups the jobs by adapter, and
hands each group to the adapter. A job whose adapter raises an
`EnqueueError` keeps the error and the call goes on; any other error
leaves the call, so it gives no value at all. Where Active Record loads,
the method that the application calls first holds back the jobs that
enqueue after a commit, and hands the rest on. Both bodies end in `nil`. -/

/-- What happened to one job of the call. -/
inductive Enqueue where
  | taken | refused | heldForCommit
  deriving DecidableEq

/-- The kind of a value, as a signature names it. -/
inductive Kind where
  | nilValue | other
  deriving DecidableEq

/-- The value the call gives when no error left it: what each job did
changes the jobs, not the value. -/
def performAllLater (_jobs : List Enqueue) : Option Unit := none

def kindOf : Option Unit → Kind
  | none => .nilValue
  | some _ => .other

-- This restates the definition of performAllLater; the proof of accepted_is_the_model uses it.
theorem gives_nil (jobs : List Enqueue) : kindOf (performAllLater jobs) = .nilValue := rfl

/-- The checker of one run: each case the conformance ran gave nil, as
the model says, and the written return type is nil. -/
def accepts (observed : List Kind) (written : Kind) : Bool :=
  observed.all (· == kindOf (performAllLater [])) && written == .nilValue

/-- An accepted written return type is the model's, for any jobs. -/
theorem accepted_is_the_model (observed : List Kind) (written : Kind) (h : accepts observed written = true)
    (jobs : List Enqueue) : written = kindOf (performAllLater jobs) := by
  simp only [accepts, Bool.and_eq_true, beq_iff_eq] at h
  rw [gives_nil]
  exact h.2

/-- A written return of another kind is refused, whatever the runs gave. -/
theorem other_written_refused (observed : List Kind) : accepts observed .other = false := by
  simp [accepts]

end Sigfactory.PerformAllLater

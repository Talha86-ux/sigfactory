/- What ActiveModel::Validations#errors gives, for every application.

   `errors` reads `@errors ||= Errors.new(self)`: it gives what `@errors`
   holds, and builds an ActiveModel::Errors there when it holds nil. The
   library's other writes of `@errors`, in `initialize_dup` and
   `init_internals`, put nil there.

   So while only the library writes `@errors`, it holds nil or an Errors
   (`library_keeps_it_errors`), and every read gives an Errors, never nil
   (`read_gives_errors`). A dup's first read builds its own
   (`a_reset_builds_a_new_one`). A write of another value from outside
   breaks it (`an_outside_write_breaks_it`), which the contract's
   assumption rules out. Ruby decodes the observations of one run. -/
namespace Sigfactory.ModelErrors

/-- What `@errors` can hold: an ActiveModel::Errors, told apart by the
    order it was built in, or any other value. -/
inductive Value where
  | errors (built : Nat)
  | other
  deriving DecidableEq

/-- A record's `@errors`, and how many Errors were built so far. -/
structure Record where
  ivar : Option Value
  built : Nat

/-- `errors`: what `@errors` holds, else a new Errors, kept there. -/
def read (record : Record) : Value × Record :=
  match record.ivar with
  | some value => (value, record)
  | none => (.errors record.built, { ivar := some (.errors record.built), built := record.built + 1 })

/-- `initialize_dup` and `init_internals`: `@errors = nil`. -/
def reset (record : Record) : Record := { record with ivar := none }

/-- The calls of the library that touch `@errors`. -/
inductive Step where
  | read
  | reset

def run : List Step → Record → Record
  | [], record => record
  | .read :: rest, record => run rest (read record).2
  | .reset :: rest, record => run rest (reset record)

/-- `@errors` holds nil or an Errors. -/
def Good (record : Record) : Prop := record.ivar ≠ some .other

theorem read_keeps_good (record : Record) (h : Good record) : Good (read record).2 := by
  unfold read Good at *
  cases hv : record.ivar <;> simp_all

/-- While only the library writes `@errors`, it holds nil or an Errors. -/
theorem library_keeps_it_errors : ∀ (steps : List Step) (record : Record), Good record → Good (run steps record)
  | [], _, h => h
  | .read :: rest, record, h => library_keeps_it_errors rest _ (read_keeps_good record h)
  | .reset :: rest, record, _ => library_keeps_it_errors rest _ (by simp [Good, reset])

/-- Every read gives an Errors, never nil, while `@errors` holds nil or
    an Errors. -/
theorem read_gives_errors (record : Record) (h : Good record) : ∃ built, (read record).1 = .errors built := by
  unfold read
  cases hv : record.ivar with
  | none => exact ⟨_, rfl⟩
  | some value =>
    cases value with
    | errors built => exact ⟨built, rfl⟩
    | other => exact absurd hv h

/-- After a reset, as on a dup, the next read builds a new Errors. -/
theorem a_reset_builds_a_new_one (record : Record) :
    (read (reset record)).1 = .errors record.built := rfl

/-- Another value written to `@errors` from outside is what errors gives. -/
theorem an_outside_write_breaks_it : (read { ivar := some .other, built := 0 }).1 = .other := rfl

/-- The class an Errors is. -/
def errorsClass : String := "ActiveModel::Errors"

/-- What the conformance saw: errors gave an object of that class on
    each kind of record, the written signature returns that class, and
    a dup's errors was not its original's. -/
def agrees (classes : List String) (dupShares : Bool) (written : String) : Bool :=
  !classes.isEmpty && classes.all (fun given => decide (given = errorsClass)) && decide (written = errorsClass) && !dupShares

theorem agrees_sound (classes : List String) (dupShares : Bool) (written : String)
    (h : agrees classes dupShares written = true) :
    (∀ given ∈ classes, given = errorsClass) ∧ written = errorsClass ∧ dupShares = false := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at h
  exact ⟨h.1.1.2, h.1.2, h.2⟩

end Sigfactory.ModelErrors

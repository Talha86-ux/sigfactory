/- When each callback runs against the write of the row, for every
   application.

   `Core#initialize` runs the initialize callbacks before `new` returns,
   so before any save. `Validations#save` runs `valid?` first, whose
   `run_validations!` runs the before validation callbacks, then the
   validate callbacks, then the after validation callbacks.
   `Callbacks#create_or_update` wraps `Persistence#create_or_update` in
   the save chain, which takes `_create_record` for a new record and
   `_update_record` for a saved one, each wrapped in its own chain; the
   row is written inside the innermost block. So the before and around
   callbacks of those chains, and every validation callback, run before
   the write (`early_runs_before_the_write`), and the after callbacks of
   save, create, and update run after it (`after_runs_after_the_write`).
   Ruby decodes the chains one run of the conformance saw. -/
namespace Sigfactory.UnsavedCallbacks

/-- A callback chain; `other` is one this model does not hold, which a
    run decodes so that Lean refuses it. -/
inductive Chain where
  | initialize | validation | validate | save | create | update | other
  deriving DecidableEq, Repr

inductive Kind where
  | before | around | after | other
  deriving DecidableEq, Repr

/-- One step of a save: a callback, or the write of the row. -/
inductive Step where
  | hook (chain : Chain) (kind : Kind)
  | write
  deriving DecidableEq, Repr

/-- The steps of `new` then `save` (`fresh`), or of `save` on a loaded
    record: the initialize callbacks of a loaded record ran at its load,
    with its row, so they are not part of the save. -/
def steps (fresh : Bool) : List Step :=
  (if fresh then [.hook .initialize .after] else []) ++
  [.hook .validation .before, .hook .validate .before, .hook .validation .after,
   .hook .save .before, .hook .save .around] ++
  (if fresh then [.hook .create .before, .hook .create .around]
   else [.hook .update .before, .hook .update .around]) ++
  [.write] ++
  (if fresh then [.hook .create .after] else [.hook .update .after]) ++
  [.hook .save .after]

/-- The steps before the write. -/
def beforeWrite (fresh : Bool) : List Step := (steps fresh).takeWhile (· ≠ .write)

/-- The callbacks the contract names as running before the write. -/
def early : List (Chain × Kind) :=
  [(.initialize, .after), (.validation, .before), (.validate, .before), (.validation, .after),
   (.save, .before), (.save, .around), (.create, .before), (.create, .around),
   (.update, .before), (.update, .around)]

theorem early_runs_before_the_write (fresh : Bool) (chain : Chain) (kind : Kind)
    (h : (chain, kind) ∈ early) (ran : Step.hook chain kind ∈ steps fresh) :
    Step.hook chain kind ∈ beforeWrite fresh := by
  cases fresh <;> simp [early] at h <;> rcases h with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;> simp_all [steps, beforeWrite]

/-- A callback the contract names as running before the write. -/
def isEarly : Step → Bool
  | .hook chain kind => early.contains (chain, kind)
  | .write => false

theorem every_step_before_the_write_is_an_early_hook (fresh : Bool) :
    (beforeWrite fresh).all isEarly = true := by
  cases fresh <;> decide

theorem after_runs_after_the_write (fresh : Bool) (chain : Chain)
    (h : chain = .save ∨ chain = .create ∨ chain = .update) :
    Step.hook chain .after ∉ beforeWrite fresh := by
  cases fresh <;> rcases h with rfl | rfl | rfl <;> decide

/-- The checker `certify` asks about one run: the chains the
    conformance saw run before the write over a new record's save and an
    update are exactly the ones the model puts there. -/
def agrees (seen : List (Chain × Kind)) : Bool :=
  seen.all (fun pair => early.contains pair) && early.all (fun pair => seen.contains pair)

theorem agrees_sound (seen : List (Chain × Kind)) (h : agrees seen = true) :
    ∀ pair, pair ∈ seen ↔ pair ∈ early := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  intro pair
  exact ⟨h.1 pair, h.2 pair⟩

end Sigfactory.UnsavedCallbacks

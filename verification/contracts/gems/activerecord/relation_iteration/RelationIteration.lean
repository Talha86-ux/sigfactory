import Std

-- Iteration of a relation's records: with a block, each yields every
-- record and returns the same records; without one, it gives an
-- enumerator of them. The contract writes `each` of a model's relation
-- and collection from this, so the checker below holds the written
-- overloads to it.
namespace Sigfactory.RelationIteration

inductive RowIteration (α : Type) where
  | block (yielded returned : List α)
  | enumerator (records : List α)

def iterateRows {α : Type} (records : List α) (withBlock : Bool) : RowIteration α :=
  if withBlock then .block records records else .enumerator records

theorem row_iteration_yields_and_returns_records {α : Type} (records : List α) :
    iterateRows records true = .block records records := rfl

theorem deferred_iteration_retains_records {α : Type} (records : List α) :
    iterateRows records false = .enumerator records := rfl

/-- What one written overload of `each` gives: the array of a type, the
enumerator of a type over the array of another, or a type written
another way. -/
inductive Result where
  | array (element : String)
  | enumerator (element returned : String)
  | other (text : String)
  deriving DecidableEq

/-- The type a written overload gives for one shape of iteration: the
block's parameter is what is yielded, and the array or the enumerator is
what is returned. -/
def written (model : String) : RowIteration String → Option String × Result
  | .block _ _ => (some model, .array model)
  | .enumerator _ => (none, .enumerator model model)

/-- Whether the written overloads of a model's `each` are the two shapes
of iteration over the model's records, in order: with a block, then
without one. -/
def iterates (model : String) (overloads : List (Option String × Result)) : Bool :=
  overloads == [written model (iterateRows [] true), written model (iterateRows [] false)]

/-- The overload with a block that passes the check yields the model's
records and returns an array of them. -/
theorem the_block_takes_and_returns_the_records (model : String)
    (overloads : List (Option String × Result)) (checked : iterates model overloads = true) :
    overloads.head? = some (some model, .array model) := by
  simp [iterates] at checked
  simp [checked, written, iterateRows]

/-- An overload left out does not pass. -/
theorem one_overload_is_refused (model : String) (overload : Option String × Result) :
    iterates model [overload] = false := by
  simp [iterates]

end Sigfactory.RelationIteration

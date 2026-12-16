-- Batch iteration of a relation's records: find_in_batches yields each
-- batch as an array of records and find_each yields the records of every
-- batch one by one; with a block both return nil, and without one they
-- give an enumerator of what the block would take. The contract writes
-- find_each and find_in_batches of a model's relation and collection
-- from this, so the checker below holds the written overloads to it.
namespace Sigfactory.RelationBatches

/-- The records find_each yields: those of every batch, in order. -/
def eachRecord {α : Type} (batches : List (List α)) : List α := batches.flatten

/-- find_each yields every record that find_in_batches yields in a batch. -/
theorem each_yields_the_records_of_the_batches {α : Type} (batches : List (List α)) (record : α) :
    record ∈ eachRecord batches ↔ ∃ batch ∈ batches, record ∈ batch := by
  simp [eachRecord, List.mem_flatten]

/-- The two methods: find_each yields a record, find_in_batches an
array of them. -/
inductive Method where
  | each
  | inBatches
  deriving DecidableEq

/-- What a block takes: a record of a class, an array of them, or a type
written another way. -/
inductive Shape where
  | record (name : String)
  | array (name : String)
  | other (text : String)
  deriving DecidableEq

/-- What one written overload returns: nil, an enumerator of a shape over
nil, or a type written another way. -/
inductive Result where
  | nothing
  | enumerator (shape : Shape)
  | other (text : String)
  deriving DecidableEq

/-- The keywords both methods take, each untyped, in the order of the def. -/
def options : List String :=
  ["start: untyped", "finish: untyped", "batch_size: untyped", "error_on_ignore: untyped", "cursor: untyped", "order: untyped"]

/-- What the block of a method takes for a model's records. -/
def yielded : Method → String → Shape
  | .each, model => .record model
  | .inBatches, model => .array model

/-- The overloads batching gives a model's rows: with a block, the
records or their arrays yielded and nil returned; without one, the
enumerator of what the block would take. -/
def written (method : Method) (model : String) : List (List String × Option Shape × Result) :=
  [(options, some (yielded method model), .nothing), (options, none, .enumerator (yielded method model))]

/-- Whether the written overloads of a method are the two that batching
gives, in order. -/
def batches (method : Method) (model : String) (overloads : List (List String × Option Shape × Result)) : Bool :=
  overloads == written method model

/-- An overload with a block that passes the check returns nil and its
block takes what the method yields. -/
theorem the_block_form_returns_nil (method : Method) (model : String)
    (overloads : List (List String × Option Shape × Result)) (checked : batches method model overloads = true) :
    overloads.head? = some (options, some (yielded method model), .nothing) := by
  simp [batches] at checked
  simp [checked, written]

/-- find_in_batches does not pass as find_each: the block takes an array. -/
theorem an_array_is_no_record (model : String) :
    batches .each model (written .inBatches model) = false := by
  simp [batches, written, yielded]

/-- An overload left out does not pass. -/
theorem one_overload_is_refused (method : Method) (model : String) (overload : List String × Option Shape × Result) :
    batches method model [overload] = false := by
  simp [batches, written]

end Sigfactory.RelationBatches

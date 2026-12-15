-- The model of a record's column writers: Active Model assigns each key
-- of a hash by calling its writer (`public_send("#{key}=", value)`), so
-- a column writer takes and returns the type of its `create_attributes`
-- field, and exists only where `Model.new` is typed or a booted copy of
-- the application confirms no custom writer above Active Record.

namespace Sigfactory.ColumnWriters

/-- Active Model assigns a hash by calling each key's writer in turn
(`public_send("#{key}=", value)`), so a writer takes what the hash field
takes. -/
def assign {σ α : Type} (write : σ → String → α → σ) (record : σ) (attributes : List (String × α)) : σ :=
  attributes.foldl (fun state pair => write state pair.1 pair.2) record

theorem assign_one {σ α : Type} (write : σ → String → α → σ) (record : σ) (key : String) (value : α) :
    assign write record [(key, value)] = write record key value := rfl

theorem assign_append {σ α : Type} (write : σ → String → α → σ) (record : σ) (first rest : List (String × α)) :
    assign write record (first ++ rest) = assign write (assign write record first) rest := by
  simp [assign, List.foldl_append]

/-- Whether one writer in the signatures matches its expected method type. -/
def writerMatches (actual : List (String × String)) (column type : String) : Bool :=
  actual.any (fun pair => pair.1 == column && pair.2 == type)

/-- Every expected column writer is present with the type of its
`create_attributes` field, and at least one guard (`Model.new` typed or a
booted copy) holds whenever any writer is written. -/
def writersVerified (guarded : Bool) (actual : List (String × String)) (expected : List (String × String)) : Bool :=
  (expected.isEmpty || guarded) && expected.all (fun pair => writerMatches actual pair.1 pair.2)

theorem unguarded_allows_no_writers (actual expected : List (String × String))
    (ok : writersVerified false actual expected = true) : expected = [] := by
  cases expected with
  | nil => rfl
  | cons head tail => simp [writersVerified] at ok

theorem missing_writer_refused (guarded : Bool) (column type : String) (rest : List (String × String)) :
    writersVerified guarded [] ((column, type) :: rest) = false := by
  simp [writersVerified, writerMatches]

theorem verified_writer_present (guarded : Bool) (actual expected : List (String × String))
    (ok : writersVerified guarded actual expected = true)
    (pair : String × String) (mem : pair ∈ expected) :
    writerMatches actual pair.1 pair.2 = true := by
  simp [writersVerified] at ok
  exact ok.2 pair.1 pair.2 mem

/-- The result of assigning one value to a column writer: the returned
value is the assigned value, and the state matches hash assignment. -/
def writerResult (key value : String) : String × List (String × String) :=
  (value, assign (fun state k v => state ++ [(k, v)]) [] [(key, value)])

end Sigfactory.ColumnWriters

open Sigfactory.ColumnWriters

def main : IO Unit := do
  let cases : List (String × String × String) := [
    ("label_built", "label", "built"),
    ("label_empty", "label", ""),
    ("count_3", "count", "3")
  ]
  for (name, key, value) in cases do
    let (returned, state) := writerResult key value
    let matchesHash := state == [(key, value)]
    IO.println s!"{name} {returned}:{matchesHash}"

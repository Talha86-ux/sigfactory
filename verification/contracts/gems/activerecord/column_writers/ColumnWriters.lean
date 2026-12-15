import Names

-- The model of a record's column writers: Active Model assigns each key
-- of a hash by calling its writer (`public_send("#{key}=", value)`), so
-- a column writer takes and returns the type of its `create_attributes`
-- field, and exists only where `Model.new` is typed or a booted copy of
-- the application confirms no custom writer above Active Record.

namespace Sigfactory.ColumnWriters

open Sigfactory.Names

/-- Active Model assigns a hash by calling each key's writer in turn
(`public_send("#{key}=", value)`), so a writer takes what the hash field
takes. -/
def assign {σ α : Type} (write : σ → String → α → σ) (record : σ) (attributes : List (String × α)) : σ :=
  attributes.foldl (fun state pair => write state pair.1 pair.2) record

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

/-! The checker over 60 columns looks each expected writer up among the
written ones: thousands of string comparisons, which the kernel makes byte
by byte. A certificate proves `writersVerified` by deciding
`writersVerifiedKey`, the same checker over the numbers of the column
names, which decides the same (`writersVerified_keyed`). -/

/-- `writerMatches` over the numbers of the column names. -/
def writerMatchesKey (actual : List (Nat × String)) (column : Nat) (type : String) : Bool :=
  actual.any (fun pair => pair.1 == column && pair.2 == type)

/-- `writersVerified` over the numbers of the column names. -/
def writersVerifiedKey (guarded : Bool) (actual : List (Nat × String)) (expected : List (Nat × String)) : Bool :=
  (expected.isEmpty || guarded) && expected.all (fun pair => writerMatchesKey actual pair.1 pair.2)

theorem writersVerified_keyed (guarded : Bool) (actual expected : List (String × String)) :
    writersVerifiedKey guarded (keyed actual) (keyed expected) = writersVerified guarded actual expected := by
  simp only [writersVerifiedKey, writersVerified, writerMatchesKey, writerMatches, keyed, List.any_map,
    List.all_map, Function.comp_def, key_beq, List.isEmpty_map]

/-- A value as the conformance prints it with Ruby's `inspect`: nil is
not the empty string. -/
inductive Value where
  | none
  | text (s : String)
  | int (n : Int)
  deriving BEq

def Value.inspect : Value → String
  | .none => "nil"
  | .text s => "\"" ++ s ++ "\""
  | .int n => toString n

/-- Writing a key replaces its value, or adds it. -/
def write (state : List (String × Value)) (key : String) (value : Value) : List (String × Value) :=
  if state.any (fun pair => pair.1 == key) then
    state.map (fun pair => if pair.1 == key then (key, value) else pair)
  else
    state ++ [(key, value)]

def read (state : List (String × Value)) (key : String) : Value :=
  match state.find? (fun pair => pair.1 == key) with
  | some pair => pair.2
  | none => .none

/-- One call of a column writer on a record built from `start`: what the
call returns (the value it was handed), what the column holds after it
(the value, so writing nil over a filled column clears it), and whether
the record matches one built from the same hash with the key in it.
Only the printed cases read it, and column_writers_conformance.rb runs
those cases on the gems. -/
def writerResult (start : List (String × Value)) (key : String) (value : Value) : Value × Value × Bool :=
  let state := write start key value
  (value, read state key, state == assign write start [(key, value)])

end Sigfactory.ColumnWriters

open Sigfactory.ColumnWriters

def main : IO Unit := do
  let cases : List (String × List (String × Value) × String × Value) := [
    ("label_built", [], "label", .text "built"),
    ("label_empty", [], "label", .text ""),
    ("label_cleared", [("label", .text "built")], "label", .none),
    ("count_3", [], "count", .int 3),
    ("count_cleared", [("count", .int 3)], "count", .none)
  ]
  for (name, start, key, value) in cases do
    let (returned, stored, matchesHash) := writerResult start key value
    IO.println s!"{name} {returned.inspect}:{stored.inspect}:{matchesHash}"

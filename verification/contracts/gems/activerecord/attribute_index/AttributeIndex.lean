import Names

-- A record's `[]` reads a column or alias by name with the type `pluck`
-- gives it (or the stored column type when the model replaces the reader
-- method), and returns `untyped` for any other Symbol or String key.
namespace Sigfactory.AttributeIndex

open Sigfactory.Names

inductive AttributeResult where
  | column
  | aliasColumn
  | enumLabel
  | storedValue
  | unknown
  deriving DecidableEq

-- Only the printed cases read this, and attribute_index_conformance.rb runs them on the gems.
/-- What `record[key]` reads for each kind of attribute key. -/
def readAttribute : String → AttributeResult
  | "column" => .column
  | "alias" => .aliasColumn
  | "enum" => .enumLabel
  | "stored" => .storedValue
  | _ => .unknown

/-- Whether `[]` ends with the untyped fallback overload and types every
expected column key with its expected return type. `lookup` gives the return type that `[]` gives one
literal Symbol key. -/
def indexed (table : List (String × String)) (fallback : String)
    (expected : List (String × String)) : Bool :=
  fallback == "(::Symbol | ::String) -> untyped" &&
    expected.all (fun entry => lookup table entry.1 == some entry.2)

/-- Every expected column key in an accepted `[]` declaration has its
expected return type. -/
theorem indexed_columns_have_expected_type (table : List (String × String))
    (fallback : String) (expected : List (String × String))
    (checked : indexed table fallback expected = true)
    (key type : String) (member : (key, type) ∈ expected) :
    lookup table key = some type := by
  simp [indexed] at checked
  exact checked.2 key type member

/-- A column key left out of `[]` does not pass. -/
theorem a_missing_column_is_refused (table : List (String × String))
    (fallback : String) (expected : List (String × String))
    (key type : String) (member : (key, type) ∈ expected)
    (missing : lookup table key = none) :
    indexed table fallback expected = false := by
  cases h : indexed table fallback expected
  · rfl
  · simp [indexed] at h
    have found := h.2 key type member
    simp [missing] at found

/-! The checker over 60 columns looks each expected key up among the keys of
the table: thousands of string comparisons, which the kernel makes byte by
byte. A certificate proves `indexed` by deciding `indexedKey`, the same
checker over the numbers of the keys, which decides the same
(`indexed_keyed`). -/

/-- `indexed` over the numbers of the keys. -/
def indexedKey (table : List (Nat × String)) (fallback : String) (expected : List (Nat × String)) : Bool :=
  fallback == "(::Symbol | ::String) -> untyped" &&
    expected.all (fun entry => lookupKey table entry.1 == some entry.2)

theorem indexed_keyed (table : List (String × String)) (fallback : String) (expected : List (String × String)) :
    indexedKey (keyed table) fallback (keyed expected) = indexed table fallback expected := by
  simp only [indexedKey, indexed, show keyed expected = expected.map (fun entry => (key entry.1, entry.2)) from rfl,
    List.all_map, Function.comp_def, lookupKey_keyed]

end Sigfactory.AttributeIndex

open Sigfactory.AttributeIndex in
def main : IO Unit := do
  for key in ["column", "alias", "enum", "stored", "other"] do
    let answer := match readAttribute key with
      | .column => "column"
      | .aliasColumn => "alias"
      | .enumLabel => "enum"
      | .storedValue => "stored"
      | .unknown => "unknown"
    IO.println s!"{key} {answer}"

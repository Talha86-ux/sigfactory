/- What pluck of a NOT NULL column gives, for every application.

   `pluck` on the class or on a relation that is not loaded reads the
   rows of the table and deserializes each stored value with the
   column's type; on a loaded relation it maps the loaded records, and a
   relation of the class is loaded only from the table. Each type's
   `deserialize` gives nil for a stored nil, and else a value, except
   for a stored value the type itself never writes: Integer reads a
   blank String as nil, and Boolean reads an empty String as nil.

   So for a column whose stored values the column's own type wrote,
   which a NOT NULL column holds in every row, each element is a value
   (`pluck_of_stored_rows_gives_values`), of every kind
   (`deserialize_of_written_is_a_value`). A collection can hold a record
   built on it and not saved, whose element is nil
   (`a_built_record_gives_nil`), which is why the contract leaves the
   pluck of a collection as it is. A value no type writes can read as nil
   (`boolean_reads_empty_as_nil`), which is why the contract assumes the
   stored values are the type's own. Ruby decodes the notes of one run. -/
namespace Sigfactory.PluckedColumns

inductive Kind where
  | integer | bigint | string | text | boolean | datetime
  deriving DecidableEq

section
variable {S T : Type}

/-- A stored value as the deserializers read it: its text, with whether
    it is blank or empty, as the database adapter hands it over. -/
structure Stored (S : Type) where
  text : S
  blank : Bool

/-- `deserialize` of each kind on a stored value, with `parse` the
    datetime codec: none is nil. -/
def deserialize (parse : S → Option T) : Kind → Option (Stored S) → Option Unit
  | _, none => none
  | .integer, some value | .bigint, some value => if value.blank then none else some ()
  | .string, some _ | .text, some _ => some ()
  | .boolean, some value => if value.blank then none else some ()
  | .datetime, some value => (parse value.text).map (fun _ => ())

/-- What the column's own type writes: never NULL in a NOT NULL column,
    never blank for an integer or a boolean, and a time the codec reads
    back for a datetime. -/
def Written (parse : S → Option T) (kind : Kind) (value : Option (Stored S)) : Prop :=
  match value with
  | none => False
  | some stored =>
    match kind with
    | .integer | .bigint | .boolean => stored.blank = false
    | .string | .text => True
    | .datetime => (parse stored.text).isSome

theorem deserialize_of_written_is_a_value (parse : S → Option T) (kind : Kind) (value : Option (Stored S))
    (h : Written parse kind value) : (deserialize parse kind value).isSome := by
  cases value with
  | none => exact absurd h id
  | some stored =>
    cases kind <;> simp_all [Written, deserialize]

/-- A row pluck reads: one stored in the table, or a record built on a
    collection and not saved, whose column is unset. -/
inductive Row (S : Type) where
  | stored (value : Option (Stored S))
  | built

/-- The element of one row: the deserialized stored value, or nil for a
    built record. -/
def element (parse : S → Option T) (kind : Kind) : Row S → Option Unit
  | .stored value => deserialize parse kind value
  | .built => none

/-- On the class and on a relation, every row is stored, with a value the
    column's own type wrote, so each element is a value. -/
theorem pluck_of_stored_rows_gives_values (parse : S → Option T) (kind : Kind) (values : List (Option (Stored S)))
    (h : ∀ value ∈ values, Written parse kind value) :
    ∀ e ∈ (values.map Row.stored).map (element parse kind), e.isSome := by
  intro e he
  simp only [List.map_map, List.mem_map] at he
  obtain ⟨value, hmem, rfl⟩ := he
  exact deserialize_of_written_is_a_value parse kind value (h value hmem)

theorem a_built_record_gives_nil (parse : S → Option T) (kind : Kind) : element parse kind (Row.built : Row S) = none := rfl

theorem boolean_reads_empty_as_nil (parse : S → Option T) (text : S) :
    deserialize parse .boolean (some ⟨text, true⟩) = none := rfl

end

/-- The kinds the conformance saw give a value for each row. -/
def known : List Kind := [.integer, .bigint, .string, .text, .boolean, .datetime]

/-- What the conformance saw and the run wrote: it saw every kind give a
    value, and each column the run typed is of a kind it saw. -/
def agrees (seen : List Kind) (columns : List Kind) : Bool :=
  known.all seen.contains && columns.all seen.contains

theorem agrees_sound (seen columns : List Kind) (h : agrees seen columns = true) :
    (∀ kind ∈ known, kind ∈ seen) ∧ ∀ kind ∈ columns, kind ∈ seen := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  exact h

end Sigfactory.PluckedColumns

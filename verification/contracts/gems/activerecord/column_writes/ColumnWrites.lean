/- What a record's column writer changes, for every application.

   A column writer calls `_write_attribute`, which writes the record's
   attribute set at the one name it was given (`write_from_user`). A
   belongs_to reader gives its loaded target unless the target is stale,
   that is unless the key it was loaded with (`stale_state`, the
   owner's foreign key column) differs from the key the record holds
   now, and else loads the row of the key the record holds.

   So after a write of column `c`: `c`'s reader gives the value written
   (`column_reads_its_write`), every other column's reader gives what it
   gave (`other_column_kept`), a belongs_to keyed by another column gives
   what it gave (`unkeyed_belongs_to_kept`), and a belongs_to keyed by
   `c` gives the row of the new key (`keyed_belongs_to_reads_the_new_key`).
   No other reader changes. Ruby decodes the observations of one run. -/
namespace Sigfactory.ColumnWrites

section
variable {N V T A : Type} [DecidableEq N] [DecidableEq V]

/-- A record: its attributes by column, and for each belongs_to the key
    it was loaded with and the target it loaded, when it is loaded. -/
structure Record (N V T A : Type) where
  attrs : N → V
  cache : A → Option (V × Option T)

/-- The column writer: `@attributes.write_from_user(name, value)`. -/
def write (record : Record N V T A) (column : N) (value : V) : Record N V T A :=
  { record with attrs := fun name => if name = column then value else record.attrs name }

/-- A belongs_to reader, with `key` its foreign key column and `find`
    the row of a key: the loaded target unless it is stale, else the row
    of the key the record holds now. -/
def reader (find : V → Option T) (key : A → N) (record : Record N V T A) (assoc : A) : Option T :=
  match record.cache assoc with
  | some (loadedWith, target) => if loadedWith = record.attrs (key assoc) then target else find (record.attrs (key assoc))
  | none => find (record.attrs (key assoc))

/-- A cache is consistent when each loaded target is the row of the key
    it was loaded with, as a load leaves it. -/
def Consistent (find : V → Option T) (record : Record N V T A) : Prop :=
  ∀ assoc loadedWith target, record.cache assoc = some (loadedWith, target) → target = find loadedWith

omit [DecidableEq V] in
theorem column_reads_its_write (record : Record N V T A) (column : N) (value : V) :
    (write record column value).attrs column = value := by simp [write]

omit [DecidableEq V] in
theorem other_column_kept (record : Record N V T A) (column other : N) (value : V) (h : other ≠ column) :
    (write record column value).attrs other = record.attrs other := by simp [write, h]

/-- A belongs_to whose key is another column gives what it gave. -/
theorem unkeyed_belongs_to_kept (find : V → Option T) (key : A → N) (record : Record N V T A) (column : N)
    (value : V) (assoc : A) (h : key assoc ≠ column) :
    reader find key (write record column value) assoc = reader find key record assoc := by
  simp [reader, write, h]

/-- A belongs_to keyed by the written column gives the row of the new
    key, whether it was loaded or not. -/
theorem keyed_belongs_to_reads_the_new_key (find : V → Option T) (key : A → N) (record : Record N V T A)
    (column : N) (value : V) (assoc : A) (h : key assoc = column) (consistent : Consistent find record) :
    reader find key (write record column value) assoc = find value := by
  unfold reader
  have hv : (write record column value).attrs (key assoc) = value := by simp [write, h]
  rw [hv]
  cases hc : (write record column value).cache assoc with
  | none => rfl
  | some pair =>
    obtain ⟨loadedWith, target⟩ := pair
    simp only
    split
    · next heq => subst heq; exact consistent assoc loadedWith target hc
    · rfl

end

/-- What the conformance saw, in the order of the contract's SEEN: the
    written column read its write, another column kept its value, a
    belongs_to keyed elsewhere kept its target with no query, and one
    keyed by the column read the row of the new key, and nil for nil. -/
def agrees (seen : List Bool) : Bool := seen.length = 5 && seen.all id

theorem agrees_sound (seen : List Bool) (h : agrees seen = true) : seen.length = 5 ∧ ∀ given ∈ seen, given = true := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq, id] at h
  exact h

end Sigfactory.ColumnWrites

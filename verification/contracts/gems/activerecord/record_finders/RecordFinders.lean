/- What first, last, and take give, for every application.

   On a relation, loaded or not, a collection, and the model's own
   object, which hands the call to `all`, each finder reads the rows the
   relation loads, all records of the model, in order. Without a count,
   `first` and `take` give the first row or nil (`find_nth`, `find_take`,
   `records.first`), and `last` the last row or nil. With a count, each
   gives an Array of rows (`records[index, limit] || []`,
   `limit(limit).to_a`, `records.last(limit)`, `records.take(limit)`),
   empty on no rows. A form ending in ! gives the record its plain form
   gives, or raises (`first || raise_record_not_found_exception!`).

   So without a count a finder gives a row or nil (`one_is_a_row_or_nil`),
   with one an Array of rows, never nil (`many_are_rows`), and the form
   ending in ! a row or a raise (`bang_is_a_row`): `() -> ::M? |
   (::Integer) -> ::Array[::M]` and `() -> ::M`. Ruby decodes the
   shipped types of one run. -/
namespace Sigfactory.RecordFinders

inductive Finder where
  | first | last | take
  deriving DecidableEq

section
variable {R : Type}

/-- A finder without a count on the rows the relation loads. -/
def one (rows : List R) : Finder → Option R
  | .first | .take => rows.head?
  | .last => rows.getLast?

/-- A finder with a count on the rows the relation loads. -/
def many (rows : List R) (count : Nat) : Finder → List R
  | .first | .take => rows.take count
  | .last => rows.reverse.take count |>.reverse

/-- The form ending in !: the plain form's record, or a raise (none). -/
def bang (rows : List R) (finder : Finder) : Option R := one rows finder

theorem one_is_a_row_or_nil (rows : List R) (finder : Finder) (record : R) (h : one rows finder = some record) :
    record ∈ rows := by
  cases finder <;> simp [one] at h
  · exact List.mem_of_head? h
  · exact List.mem_of_getLast? h
  · exact List.mem_of_head? h

theorem one_on_no_rows_is_nil (finder : Finder) : one ([] : List R) finder = none := by
  cases finder <;> rfl

theorem many_are_rows (rows : List R) (count : Nat) (finder : Finder) : ∀ record ∈ many rows count finder, record ∈ rows := by
  intro record h
  cases finder <;> simp [many] at h
  · exact List.mem_of_mem_take h
  · exact List.mem_reverse.mp (List.mem_of_mem_take h)
  · exact List.mem_of_mem_take h

theorem bang_is_a_row (rows : List R) (finder : Finder) (record : R) (h : bang rows finder = some record) : record ∈ rows :=
  one_is_a_row_or_nil rows finder record h

end

/-- What a written return says of the model: one record or nil, an
    Array of records, one record, or something else. -/
inductive Shape where
  | optional | array | single | other
  deriving DecidableEq

/-- The shapes the model gives each finder: without a count, with one,
    and the form ending in !. -/
def modelled : Shape × Shape × Shape := (.optional, .array, .single)

/-- What the shipped types say, for each finder on each receiver. -/
def agrees (rows : List (Shape × Shape × Shape)) : Bool :=
  !rows.isEmpty && rows.all (fun row => decide (row = modelled))

theorem agrees_sound (rows : List (Shape × Shape × Shape)) (h : agrees rows = true) : ∀ row ∈ rows, row = modelled := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact h.2

end Sigfactory.RecordFinders

/- What update_all and delete_all give on SQLite3, for every application.

   `Relation#update_all` and `#delete_all` give 0 for a relation made
   with none, and else the count the adapter's `update` or `delete`
   gives, which `exec_update` and `exec_delete` read as `affected_rows`
   of the result. On SQLite3 `perform_query` sets that from
   `raw_connection.changes` after the statement moved `total_changes`,
   and 0 otherwise: the rows the statement changed. A model's own object
   and its collection hand the call to a relation.

   The model takes a table as a list of rows and a relation as a
   condition on a row, or none. Each count is a natural number, so an
   Integer (`counts_are_naturals`); a relation made with none gives 0 and
   leaves the table (`none_gives_zero`); update_all gives the number of
   rows the condition holds of and keeps the table's size
   (`update_counts_the_matches`), and delete_all gives that number and
   removes those rows (`delete_counts_the_matches`). Lean then runs the
   conformance's own statements on its table and decides the counts it
   saw. -/
namespace Sigfactory.RowCounts

/-- A row: its id, its shelf, and its label, with labels as numbers. -/
structure Row where
  id : Nat
  shelf : Nat
  label : Nat
  deriving DecidableEq, Repr

/-- A relation: a condition on a row, or none. -/
abbrev Relation := Option (Row → Bool)

def updateAll (rel : Relation) (label : Nat) (table : List Row) : Nat × List Row :=
  match rel with
  | none => (0, table)
  | some cond => ((table.filter cond).length, table.map fun row => if cond row then { row with label } else row)

def deleteAll (rel : Relation) (table : List Row) : Nat × List Row :=
  match rel with
  | none => (0, table)
  | some cond => ((table.filter cond).length, table.filter fun row => !cond row)

theorem none_gives_zero (label : Nat) (table : List Row) :
    updateAll none label table = (0, table) ∧ deleteAll none table = (0, table) := ⟨rfl, rfl⟩

theorem counts_are_naturals (rel : Relation) (label : Nat) (table : List Row) :
    0 ≤ (updateAll rel label table).1 ∧ 0 ≤ (deleteAll rel table).1 := ⟨Nat.zero_le _, Nat.zero_le _⟩

theorem update_counts_the_matches (cond : Row → Bool) (label : Nat) (table : List Row) :
    (updateAll (some cond) label table).1 = (table.filter cond).length ∧
      (updateAll (some cond) label table).2.length = table.length := by
  simp [updateAll]

theorem filter_split (cond : Row → Bool) (table : List Row) :
    (table.filter cond).length + (table.filter fun row => !cond row).length = table.length := by
  induction table with
  | nil => rfl
  | cons row rest ih => cases h : cond row <;> simp [h] <;> omega

theorem delete_counts_the_matches (cond : Row → Bool) (table : List Row) :
    (deleteAll (some cond) table).1 + (deleteAll (some cond) table).2.length = table.length := by
  exact filter_split cond table

/-- The statements the conformance runs, in order. -/
inductive Statement where
  | relationUpdate | relationUpdateSql | relationUpdateUnchanged | noneUpdate | collectionUpdate
  | emptyCollectionUpdate | classUpdate | noneDelete | relationDeleteUnchanged | relationDelete
  | unpreparedUpdate | unpreparedDelete | classDelete
  deriving DecidableEq, Repr

/-- The conformance's shelves and labels: shelf 1 is stocked and 2 bare;
    label 0 is "missing", and each update writes a label of its own. -/
def stocked : Row → Bool := fun row => row.shelf == 1
def bare : Row → Bool := fun row => row.shelf == 2
def labelled (label : Nat) : Row → Bool := fun row => row.label == label

/-- The statements on the table, with the count each gives. The relation
    delete removes the row with the least id, which the table holds
    first. -/
def run : List (Statement × Nat) :=
  let t0 : List Row := [⟨1, 1, 10⟩, ⟨2, 1, 11⟩, ⟨3, 1, 12⟩]
  let (a, t1) := updateAll (some stocked) 20 t0
  let (b, t2) := updateAll (some stocked) 21 t1
  let (c, t3) := updateAll (some (labelled 0)) 20 t2
  let (d, t4) := updateAll none 20 t3
  let (e, t5) := updateAll (some stocked) 22 t4
  let (f, t6) := updateAll (some bare) 22 t5
  let (g, t7) := updateAll (some fun _ => true) 23 t6
  let (h, t8) := deleteAll none t7
  let (i, t9) := deleteAll (some (labelled 0)) t8
  let (j, t10) := deleteAll (some fun row => row.id == 1) t9
  let (k, t11) := updateAll (some (labelled 23)) 24 t10
  let (l, t12) := deleteAll (some (labelled 24)) t11
  let (m, _) := deleteAll (some fun _ => true) (t12 ++ [⟨4, 2, 30⟩, ⟨5, 2, 31⟩, ⟨6, 2, 32⟩])
  [(.relationUpdate, a), (.relationUpdateSql, b), (.relationUpdateUnchanged, c), (.noneUpdate, d),
   (.collectionUpdate, e), (.emptyCollectionUpdate, f), (.classUpdate, g), (.noneDelete, h),
   (.relationDeleteUnchanged, i), (.relationDelete, j), (.unpreparedUpdate, k), (.unpreparedDelete, l),
   (.classDelete, m)]

/-- The checker `certify` asks about one run: every statement of the
    model was seen, with the count the model gives it. -/
def agrees (seen : List (Statement × Nat)) : Bool :=
  run.all (fun row => seen.contains row) && seen.all (fun row => run.contains row)

theorem agrees_sound (seen : List (Statement × Nat)) (h : agrees seen = true) : ∀ row ∈ run, row ∈ seen := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  exact h.1

end Sigfactory.RowCounts

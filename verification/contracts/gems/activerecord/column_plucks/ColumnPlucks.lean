import Std

-- The model of pluck by column name. One column gives an Array of its
-- type; two columns, in the order asked for and the same column twice
-- included, give an Array of pairs of their types; three or more give an
-- Array of untyped rows over the same names. The checker holds the
-- written overloads to that list, in the order the rule writes it.
namespace Sigfactory.ColumnPlucks

/-- One written overload of pluck. -/
inductive Overload where
  | single (name type : String)
  | pair (left right leftType rightType : String)
  | rest (names : List String)
  | other
  deriving DecidableEq

/-- The overloads the rule writes for the columns and their types. -/
def expected (columns : List (String × String)) : List Overload :=
  match columns with
  | [] => []
  | _ =>
    columns.map (fun c => .single c.1 c.2) ++
      columns.flatMap (fun l => columns.map (fun r => .pair l.1 r.1 l.2 r.2)) ++
      [.rest (columns.map Prod.fst)]

def pluckWritten (columns : List (String × String)) (written : List Overload) : Bool :=
  decide (written = expected columns)

theorem no_column_gives_no_pluck : expected [] = [] := rfl

theorem each_column_is_plucked_alone (columns : List (String × String)) (column : String × String)
    (h : column ∈ columns) : Overload.single column.1 column.2 ∈ expected columns := by
  cases columns with
  | nil => simp at h
  | cons head tail =>
    simp only [expected]
    exact List.mem_append_left _ (List.mem_append_left _ (List.mem_map.mpr ⟨column, h, rfl⟩))

theorem a_pair_keeps_its_order (columns : List (String × String)) (left right : String × String)
    (hl : left ∈ columns) (hr : right ∈ columns) :
    Overload.pair left.1 right.1 left.2 right.2 ∈ expected columns := by
  cases columns with
  | nil => simp at hl
  | cons head tail =>
    simp only [expected]
    exact List.mem_append_left _ (List.mem_append_right _
      (List.mem_flatMap.mpr ⟨left, hl, List.mem_map.mpr ⟨right, hr, rfl⟩⟩))

end Sigfactory.ColumnPlucks

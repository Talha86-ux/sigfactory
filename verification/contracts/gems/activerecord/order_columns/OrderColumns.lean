import Std

-- The model of `order` and `last` on a model, its relation, and its
-- collection. `order` takes a column of the model as a Symbol, a hash of
-- columns to a direction, an `Arel.sql` literal, or a plain String that
-- names a column with an optional direction in either case. `last` gives
-- a record or nil, and `last(n)` the last n rows in the relation's order.
-- The checkers below hold the written overloads to those forms.
namespace Sigfactory.OrderColumns

inductive LastResult (α : Type) where
  | single (record : Option α)
  | many (records : List α)
  deriving DecidableEq

/-- `last` with no count gives the last row or nil; `last(n)` gives the
last n rows in order. -/
def selectLast {α : Type} (rows : List α) (limit : Option Nat) : LastResult α :=
  match limit with
  | none => .single rows.getLast?
  | some n => .many (rows.drop (rows.length - n))

theorem last_on_empty {α : Type} : selectLast ([] : List α) none = .single none := rfl

theorem last_count_retains_row_type {α : Type} (rows : List α) (count : Nat) :
    selectLast rows (some count) = .many (rows.drop (rows.length - count)) := rfl

/-- What `Arel.sql` is handed: a plain String, or a literal it made before. -/
inductive SqlText where
  | text (sql : String)
  | literal (sql : String)
  deriving DecidableEq

inductive SqlNode where
  | literal (sql : String)
  | bound (sql : String) (binds : Nat)
  deriving DecidableEq

/-- `Arel.sql(sql, *binds)`: a literal stays as it is, a String with no
binds becomes a literal, and binds make a bound literal. -/
def arelSql : SqlText → Nat → SqlNode
  | .literal sql, _ => .literal sql
  | .text sql, 0 => .literal sql
  | .text sql, binds + 1 => .bound sql (binds + 1)

theorem plain_sql_is_literal (sql : String) : arelSql (.text sql) 0 = .literal sql := rfl

theorem literal_sql_is_kept (sql : String) (binds : Nat) : arelSql (.literal sql) binds = .literal sql := by
  cases binds <;> rfl

theorem bound_sql_is_not_literal (sql : String) (binds : Nat) (more : 0 < binds) (other : String) :
    arelSql (.text sql) binds ≠ .literal other := by
  cases binds with
  | zero => cases more
  | succ n => simp [arelSql]

/-- How a plain String that `order` takes ends after the column's name. -/
inductive Suffix where
  | bare
  | ascUpper
  | descUpper
  | ascLower
  | descLower
  deriving DecidableEq

/-- The strings Rails takes without `Arel.sql` for one column. -/
def suffixes : List Suffix := [.bare, .ascUpper, .descUpper, .ascLower, .descLower]

/-- What the written `order` overloads give one column: its Symbol in the
first overload and in its rest, the type of its field in the hash (none
where the field is absent or required), and the endings of its plain
Strings in the last overload and in its rest. -/
structure Forms where
  key : Bool
  rest : Bool
  direction : Option String
  texts : List Suffix
  restTexts : List Suffix
  deriving DecidableEq

/-- One column is written in every form `order` takes: the Symbol and the
hash on every lock, and the plain Strings where the finders stand (`raw`). -/
def formsWritten (raw : Bool) (forms : Forms) : Bool :=
  forms.key && forms.rest && forms.direction == some ":asc | :desc" &&
    (!raw || (suffixes.all (fun ending => forms.texts.contains ending) &&
      suffixes.all (fun ending => forms.restTexts.contains ending)))

/-- Every column is written in every form. -/
def columnsWritten (raw : Bool) (columns : List (String × Forms)) : Bool :=
  columns.all (fun column => formsWritten raw column.2)

/-- What one `order` overload takes. -/
inductive Takes where
  | keys
  | fields
  | literal
  | texts
  | other
  deriving DecidableEq

/-- One overload as written: what it takes, whether a rest of the same
type follows, and what it gives. -/
structure Overload where
  takes : Takes
  rest : Bool
  gives : String
  deriving DecidableEq

/-- The overloads in their order, each giving the relation: the Symbols
and the hash, and where the finders stand (`raw`) the literal and the
plain Strings. -/
def orderShape (raw : Bool) (query : String) (overloads : List Overload) : Bool :=
  overloads == [⟨.keys, true, query⟩, ⟨.fields, false, query⟩] ++
    (if raw then [⟨.literal, false, query⟩, ⟨.texts, true, query⟩] else [])

/-- The unions name each column once in each place, and nothing else:
with `columnsWritten`, the forms are exactly the
model's columns. -/
def counted (raw : Bool) (columns keys rest fields texts restTexts : Nat) : Bool :=
  let strings := if raw then suffixes.length * columns else 0
  keys == columns && rest == columns && fields == columns && texts == strings && restTexts == strings

/-- What one `last` overload takes. -/
inductive LastTakes where
  | optionalNil
  | integer
  | other
  deriving DecidableEq

/-- What one `last` overload gives, by the class it names. -/
inductive Gives where
  | optional (name : String)
  | array (name : String)
  | other
  deriving DecidableEq

/-- `last` gives the record or nil, and `last(n)` an Array of records. -/
def lastShape (target : String) (overloads : List (LastTakes × Gives)) : Bool :=
  overloads == [(.optionalNil, .optional target), (.integer, .array target)]

theorem a_column_without_its_symbol_is_refused (raw : Bool) (forms : Forms) (missing : forms.key = false) :
    formsWritten raw forms = false := by
  simp [formsWritten, missing]

theorem a_missing_column_is_refused (raw : Bool) (forms : Forms) (column : String) (rest : List (String × Forms))
    (missing : formsWritten raw forms = false) :
    columnsWritten raw ((column, forms) :: rest) = false := by
  simp [columnsWritten, missing]

theorem last_gives_the_target (target : String) (takes : LastTakes) (gives : Gives) (rest : List (LastTakes × Gives))
    (ok : lastShape target ((takes, gives) :: rest) = true) :
    takes = .optionalNil ∧ gives = .optional target := by
  simp [lastShape] at ok
  exact ⟨ok.1.1, ok.1.2⟩

end Sigfactory.OrderColumns

open Sigfactory.OrderColumns

def shown : LastResult Nat → String
  | .single none => "none"
  | .single (some row) => toString row
  | .many rows => toString rows

def sqlShown : SqlNode → String
  | .literal _ => "literal"
  | .bound _ _ => "bound"

def main : IO Unit := do
  for (label, rows, limit) in [
    ("last_empty", ([] : List Nat), (none : Option Nat)),
    ("last_one", [1, 2, 3], none),
    ("last_suffix", [1, 2, 3], some 2),
    ("last_zero", [1, 2, 3], some 0),
    ("last_past", [1, 2, 3], some 5)
  ] do
    IO.println s!"{label} {shown (selectLast rows limit)}"
  for (label, text, binds) in [
    ("sql_plain", SqlText.text "id DESC", 0),
    ("sql_kept", SqlText.literal "id DESC", 1),
    ("sql_bound", SqlText.text "id = ?", 1)
  ] do
    IO.println s!"{label} {sqlShown (arelSql text binds)}"

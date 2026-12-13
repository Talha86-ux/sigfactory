-- A single column projected from a SQL result or a loaded association.
-- Rows have already passed through their attribute decoders.
import Std

namespace Sigfactory.Pluck

variable {α : Type}

inductive Source (α : Type) where
  | sql (rows : List α)
  | loaded (targets : List α)

def project (column : α → Option String) : Source α → List (Option String)
  | .sql rows => rows.map column
  | .loaded targets => targets.map column

theorem present (column : α → Option String) (rows : List α) :
    none ∉ project column (.sql rows) ↔ ∀ row ∈ rows, column row ≠ none := by
  simp [project]

theorem appendMissing (column : α → Option String) (rows : List α)
    (newRow : α) (missing : column newRow = none) :
    project column (.loaded (rows ++ [newRow])) =
      project column (.sql rows) ++ [none] := by
  simp [project, missing]

example : project id (.sql [some "sample"]) = [some "sample"] ∧
    project id (.loaded [some "sample", none]) = [some "sample", none] := by decide

-- Several columns stay in the order they were asked for. A repeated
-- column is asked for twice. A missing value stays missing.
def columns (projectors : List (α → Option String)) : Source α → List (List (Option String))
  | .sql rows => rows.map (fun row => projectors.map (· row))
  | .loaded targets => targets.map (fun row => projectors.map (· row))

theorem duplicateColumn (column : α → Option String) (rows : List α) :
    columns [column, column] (.sql rows) =
      rows.map (fun row => [column row, column row]) := by
  simp [columns]

theorem orderMatters (left right : α → Option String) (row : α)
    (h : left row ≠ right row) :
    columns [left, right] (.sql [row]) ≠ columns [right, left] (.sql [row]) := by
  simp [columns, h]

theorem nilStays (left right : α → Option String) (row : α)
    (h : right row = none) :
    columns [left, right] (.sql [row]) = [[left row, none]] := by
  simp [columns, h]

end Sigfactory.Pluck

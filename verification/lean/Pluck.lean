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

end Sigfactory.Pluck

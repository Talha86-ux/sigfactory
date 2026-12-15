import Rows
-- A has_one reader asks the target's table for the rows that hold the
-- owner's key, in the scope's order, and takes the first. The rows here
-- are that answer; each names the key it holds and its model.
namespace Sigfactory.SingularAssociations

structure AssociationRow where
  owner : String
  model : String

def firstRelated (owner : String) (ordered : List AssociationRow) : Option AssociationRow :=
  ordered.find? (fun row => row.owner == owner)

/-- The row the reader takes holds the owner's key and is of the target. -/
theorem first_related_preserves_owner_and_model (owner target : String) (ordered : List AssociationRow)
    (typed : ∀ row ∈ ordered, row.model = target) (row : AssociationRow)
    (found : firstRelated owner ordered = some row) : row.owner = owner ∧ row.model = target := by
  have ⟨ownership, inside⟩ := Rows.found (key := owner) AssociationRow.owner found
  exact ⟨ownership, typed row inside⟩

end Sigfactory.SingularAssociations

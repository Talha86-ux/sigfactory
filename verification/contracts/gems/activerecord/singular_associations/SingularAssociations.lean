import Std

-- A has_one reader asks the target's table for the rows that hold the
-- owner's key, in the scope's order, and takes the first. The rows here
-- are that answer; each names the key it holds and its model.
namespace Sigfactory.SingularAssociations

structure AssociationRow where
  owner : String
  model : String

def firstRelated (owner : String) (ordered : List AssociationRow) : Option AssociationRow :=
  ordered.find? (fun row => row.owner == owner)

/-- With no row that holds the key, the reader is nil. -/
theorem first_related_empty (owner : String) : firstRelated owner [] = none := rfl

/-- The row the reader takes holds the owner's key and is of the target. -/
theorem first_related_preserves_owner_and_model (owner target : String) (ordered : List AssociationRow)
    (typed : ∀ row ∈ ordered, row.model = target) (row : AssociationRow)
    (found : firstRelated owner ordered = some row) : row.owner = owner ∧ row.model = target := by
  unfold firstRelated at found
  have ownership : (row.owner == owner) = true :=
    List.find?_some (p := fun (candidate : AssociationRow) => candidate.owner == owner) found
  exact ⟨beq_iff_eq.mp ownership, typed row (List.mem_of_find?_eq_some found)⟩

end Sigfactory.SingularAssociations

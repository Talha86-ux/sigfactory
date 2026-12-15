-- The model of a polymorphic association. A stored row carries the tag
-- of its owner's class and the owner's key. The inverse of an owner reads
-- the rows with the owner's tag and the owner's key as it is stored; an
-- owner whose key has no stored encoding matches no row.
namespace Sigfactory.PolymorphicAssociations

structure PolymorphicRow where
  tag : String
  key : Nat
  deriving DecidableEq

def polymorphicRows (tag : String) (encodedKey : Option Nat) (rows : List PolymorphicRow) :
    List PolymorphicRow :=
  match encodedKey with
  | none => []
  | some key => rows.filter (fun row => row.tag == tag && row.key == key)

theorem polymorphic_row_preserves_tag_and_key (tag : String) (key : Nat)
    (rows : List PolymorphicRow) (row : PolymorphicRow)
    (selected : row ∈ polymorphicRows tag (some key) rows) : row.tag = tag ∧ row.key = key := by
  simp only [polymorphicRows, List.mem_filter] at selected
  simpa using selected.2

-- This restates the definition of polymorphicRows; polymorphic_associations.rb invokes it by name.
theorem missing_encoded_key_matches_no_row (tag : String) (rows : List PolymorphicRow) :
    polymorphicRows tag none rows = [] := rfl

end Sigfactory.PolymorphicAssociations

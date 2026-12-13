import Std

namespace Sigfactory.AssociationExtension

structure Relation where
  model : String
  extensions : List String
  deriving DecidableEq

def attach (relation : Relation) (moduleName : String) : Relation :=
  { relation with extensions := moduleName :: relation.extensions }

def ordinaryQuery (relation : Relation) : Relation := relation

def arrayExtensions (_ : Relation) : List String := []

theorem attachment_preserves_model (relation : Relation) (moduleName : String) :
    (attach relation moduleName).model = relation.model := rfl

theorem ordinary_query_preserves_attachment (relation : Relation) (moduleName : String) :
    moduleName ∈ (ordinaryQuery (attach relation moduleName)).extensions := by
  simp [ordinaryQuery, attach]

theorem independent_query_does_not_acquire_extension (model extensionName : String) :
    extensionName ∉ (ordinaryQuery ⟨model, []⟩).extensions := by
  simp [ordinaryQuery]

theorem arrays_do_not_carry_query_extensions (relation : Relation) (name : String) :
    name ∉ arrayExtensions relation := by simp [arrayExtensions]

end Sigfactory.AssociationExtension

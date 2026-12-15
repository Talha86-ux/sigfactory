import Std

-- The model of a has_many collection that a module extends. A relation
-- carries the modules that extend it; attaching one keeps the model, an
-- ordinary query step keeps the modules, a query that starts elsewhere
-- has none, and the loaded Array carries none. The checker holds the
-- written reader and the module's methods to what the rule wrote.
namespace Sigfactory.AssociationExtensions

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

/-- The reader gives the collection's interface and the module, both:
the members of an intersection type, in the order the rule writes them. -/
def readerType (collection moduleName : String) : List String := [collection, moduleName]

/-- The reader is written as the collection with the module, and the
module declares each method with the type the rule found, in its order. -/
def written (collection moduleName : String) (reader : List String) (methods declared : List (String × String)) : Bool :=
  decide (reader = readerType collection moduleName) && decide (declared = methods)

theorem a_reader_without_the_module_is_refused (collection moduleName : String) :
    written collection moduleName [collection] [] [] = false := by
  simp [written, readerType]

end Sigfactory.AssociationExtensions

import Std

namespace Sigfactory.ModelQuery

structure Relation where
  model : String
  predicates : List String
  deriving DecidableEq

def whereFields (relation : Relation) (keys : List String) : Relation :=
  { relation with predicates := relation.predicates ++ keys }

theorem where_keeps_model (relation : Relation) (keys : List String) :
    (whereFields relation keys).model = relation.model := rfl

/-- `where("sql", *binds)` adds a fragment Lean does not read; the result is
still the model's relation. -/
def whereText (relation : Relation) (sql : String) : Relation :=
  { relation with predicates := relation.predicates ++ [sql] }

theorem where_text_keeps_model (relation : Relation) (sql : String) :
    (whereText relation sql).model = relation.model := rfl

/-- A where value is cast into the predicate. The search result is still
the model's relation, whether the value is one element, a list, a range,
or the records of an association. -/
inductive WhereValue where
  | one
  | list
  | range
  | records

def searched (model : String) (_value : WhereValue) : String := model

theorem where_value_is_not_the_rows (model : String) (value : WhereValue) :
    searched model value = model := rfl

inductive Arguments where
  | one
  | many (size : Nat)

inductive Result where
  | record (model : String)
  | array (models : List String)
  deriving DecidableEq

def constructed (model : String) : Arguments → Result
  | .one => .record model
  | .many size => .array (List.replicate size model)

theorem expected_batch_models (model : String) (size : Nat) :
    constructed model (.many size) = .array (List.replicate size model) := rfl

theorem create_retains_record_type_on_rollback (model : String) :
    constructed model .one = .record model := rfl

structure StoredRecord where
  model : String
  persisted : Bool
  deriving DecidableEq

def destroyModel (accepted : Bool) (record : StoredRecord) : StoredRecord :=
  if accepted then { record with persisted := false } else record

theorem rejected_destroy_returns_a_persisted_record (model : String) :
    (destroyModel false ⟨model, true⟩).persisted = true := rfl

structure NestedChild where
  owner : Nat
  id : Nat

def findNestedChild (owner id : Nat) (children : List NestedChild) : Option NestedChild :=
  children.find? (fun child => child.owner == owner && child.id == id)

theorem nested_edit_retains_owner (owner id : Nat) (children : List NestedChild)
    (child : NestedChild) (found : findNestedChild owner id children = some child) :
    child.owner = owner ∧ child.id = id := by
  unfold findNestedChild at found
  have linked : (child.owner == owner && child.id == id) = true :=
    List.find?_some (p := fun (candidate : NestedChild) => candidate.owner == owner && candidate.id == id) found
  simpa using linked

end Sigfactory.ModelQuery

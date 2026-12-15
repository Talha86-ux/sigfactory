namespace Sigfactory.ModelQuery

structure Relation where
  model : String
  predicates : List String
  deriving DecidableEq

def whereFields (relation : Relation) (keys : List String) : Relation :=
  { relation with predicates := relation.predicates ++ keys }

/-- `where("sql", *binds)` adds a fragment Lean does not read; the result is
still the model's relation. -/
def whereText (relation : Relation) (sql : String) : Relation :=
  { relation with predicates := relation.predicates ++ [sql] }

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

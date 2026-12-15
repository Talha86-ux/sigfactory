-- One hash builds one record. An array is only for create!.
namespace Sigfactory.Construction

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

/-- `Model.new` assigns the hash `create!` takes, one record at a time:
an array is not a hash, and Active Model's assignment raises on it. -/
def build (model : String) : Arguments → Option Result
  | .one => some (.record model)
  | .many _ => none

-- This restates the definition of build; construction.rb invokes it by name.
theorem build_refuses_batches (model : String) (size : Nat) :
    build model (.many size) = none := rfl

/-- Active Model assigns a hash by calling each key's writer in turn
(`public_send("#{key}=", value)`), so a writer takes what the hash field
takes. -/
def assign {σ α : Type} (write : σ → String → α → σ) (record : σ) (attributes : List (String × α)) : σ :=
  attributes.foldl (fun current pair => write current pair.1 pair.2) record

-- This restates the definition of assign; construction.rb invokes it by name.
theorem assign_one {σ α : Type} (write : σ → String → α → σ) (record : σ) (key : String) (value : α) :
    assign write record [(key, value)] = write record key value := rfl

theorem assign_append {σ α : Type} (write : σ → String → α → σ) (record : σ) (first rest : List (String × α)) :
    assign write record (first ++ rest) = assign write (assign write record first) rest := by
  simp [assign, List.foldl_append]

end Sigfactory.Construction

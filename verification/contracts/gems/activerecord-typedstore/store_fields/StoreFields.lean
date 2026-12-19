/- What a typed store's block gets and what its field declarations
   give, for every application.

   `typed_store` builds `DSL.new(store_attribute, options, &block)`, and
   DSL's `initialize` runs `yield self`: the block's argument is the
   builder that `typed_store` made, and the block's self stays the
   model. Each of `string`, `boolean`, and `integer` is one statement,
   `define_method(type) do |name, **options| @fields[name] =
   Field.new(name, type, options) end`, and an assignment in Ruby gives
   the value it assigns.

   So the block gets the builder (`block_gets_the_builder`), and a
   declaration gives the Field it made and kept at its name, with the
   method's own name as its type (`declaration_gives_its_field`), for
   any name and options. Ruby decodes the observations of one run. -/
namespace Sigfactory.StoreFields

section
variable {B R : Type}

/-- `DSL#initialize`'s `yield self`: the block runs on the builder. -/
def yieldSelf (builder : B) (block : B → R) : R := block builder

/-- The block gets the builder `typed_store` made, for any block. -/
theorem block_gets_the_builder (builder : B) (block : B → R) : yieldSelf builder block = block builder := rfl

end

section
variable {N T O : Type} [DecidableEq N]

/-- What `Field.new(name, type, options)` makes. -/
structure Field (N T O : Type) where
  name : N
  type : T
  options : O

/-- The builder's `@fields`, by name. -/
abbrev Fields (N T O : Type) := N → Option (Field N T O)

/-- A declaration made by `define_method(type)`: the assignment
    `@fields[name] = Field.new(name, type, options)`, which gives the
    value it assigns. -/
def declare (type : T) (fields : Fields N T O) (name : N) (options : O) : Field N T O × Fields N T O :=
  let field : Field N T O := ⟨name, type, options⟩
  (field, fun key => if key = name then some field else fields key)

/-- A declaration gives the Field it made, keeps it at its name, and the
    field's type is the name of the method that declared it. -/
theorem declaration_gives_its_field (type : T) (fields : Fields N T O) (name : N) (options : O) :
    let (field, after) := declare type fields name options
    after name = some field ∧ field.type = type ∧ field.name = name := by
  simp [declare]

end

/-- The declarations the conformance made, in order. -/
def declared : List String := ["string", "boolean", "integer"]

/-- What the conformance saw: the block's self was the model, its
    argument a builder of the store, and each declaration gave a Field
    whose type is the method that declared it; and the types the gem
    ships give the block the builder's class and return the Field class
    from each declaration. -/
def agrees (modelSelf builder : Bool) (types : List String) (blockArgument : String) (returns : List String) : Bool :=
  modelSelf && builder && decide (types = declared) &&
    decide (blockArgument = "ActiveRecord::TypedStore::DSL") &&
    decide (returns = declared.map (fun _ => "ActiveRecord::TypedStore::Field"))

theorem agrees_sound (modelSelf builder : Bool) (types : List String) (blockArgument : String) (returns : List String)
    (h : agrees modelSelf builder types blockArgument returns = true) :
    modelSelf = true ∧ builder = true ∧ types = declared ∧ blockArgument = "ActiveRecord::TypedStore::DSL" ∧
      returns = declared.map (fun _ => "ActiveRecord::TypedStore::Field") := by
  simp only [agrees, Bool.and_eq_true, decide_eq_true_eq] at h
  exact ⟨h.1.1.1.1, h.1.1.1.2, h.1.1.2, h.1.2, h.2⟩

end Sigfactory.StoreFields

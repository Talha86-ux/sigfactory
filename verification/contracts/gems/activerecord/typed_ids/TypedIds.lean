import Std

-- An identifier class per table, as the application's codec casts it.
-- A value is cast to the identifier of the column's own table: a number
-- or a digit string becomes one, an identifier of another table is
-- refused, and a list of loaded ids keeps the nil of a record that is
-- not saved. The certificate states these for the classes and the
-- numbers that the conformance saw.
namespace Sigfactory.TypedIds

structure Id where
  domain : String
  value : Int
  deriving DecidableEq

inductive Input where
  | absent
  | number (value : Int)
  | parsedDigits (value : Int)
  | invalidText
  | tagged (id : Id)

def cast (domain : String) : Input → Except Unit (Option Id)
  | .absent | .invalidText => .ok none
  | .number value | .parsedDigits value => .ok (some ⟨domain, value⟩)
  | .tagged id => if id.domain = domain then .ok (some id) else .error ()

def serialize (domain : String) (value : Input) : Except Unit (Option Int) :=
  match cast domain value with
  | .ok id => .ok (id.map Id.value)
  | .error e => .error e

def deserialize (domain : String) (value : Option Int) : Option Id :=
  value.map fun payload => ⟨domain, payload⟩

theorem wrong_domain_rejected (expected actual : String) (value : Int) (different : actual ≠ expected) :
    serialize expected (.tagged ⟨actual, value⟩) = .error () := by
  simp [serialize, cast, different]

theorem matching_domain_roundtrip (domain : String) (value : Int) :
    serialize domain (.tagged ⟨domain, value⟩) = .ok (some value) ∧
      deserialize domain (some value) = some ⟨domain, value⟩ := by
  simp [serialize, cast, deserialize]

theorem missing_list_entry_preserved (domain : String) :
    ([none] : List (Option Int)).map (deserialize domain) = [none] := rfl

theorem integer_and_digits_share_payload (domain : String) (value : Int) :
    cast domain (.number value) = cast domain (.parsedDigits value) := rfl

end Sigfactory.TypedIds

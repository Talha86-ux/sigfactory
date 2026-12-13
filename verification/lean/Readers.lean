-- A reader can be checked against a snapshot only while its binding stays valid.
import Std

namespace Sigfactory.Reader

inductive Ty where
  | string | integer | float | symbol | trueVal | falseVal | nil
  deriving DecidableEq, Repr

inductive Value where
  | string (s : String)
  | integer (n : Int)
  | float (x : Float)
  | symbol (name : String)
  | boolean (b : Bool)
  | nil

def typeOf : Value → Ty
  | .string _ => .string
  | .integer _ => .integer
  | .float _ => .float
  | .symbol _ => .symbol
  | .boolean true => .trueVal
  | .boolean false => .falseVal
  | .nil => .nil

inductive Expr where
  | literal (v : Value)
  | constant (name : String)

abbrev Store := String → Option Value

def eval (now : Store) : Expr → Option Value
  | .literal v => some v
  | .constant name => now name

def infer (snapshot : Store) : Expr → Option Ty
  | .literal v => some (typeOf v)
  | .constant name => (snapshot name).map typeOf

-- Changing unrelated constants does not matter.
def Stable (snapshot now : Store) : Expr → Prop
  | .literal _ => True
  | .constant name => snapshot name = now name

theorem sound {snapshot now : Store} {expr : Expr} {ty : Ty}
    (known : infer snapshot expr = some ty) (stable : Stable snapshot now expr) :
    ∃ v, eval now expr = some v ∧ typeOf v = ty := by
  cases expr with
  | literal v => exact ⟨v, rfl, Option.some.inj known⟩
  | constant name =>
    change snapshot name = now name at stable
    simp only [infer, stable, Option.map_eq_some_iff] at known
    exact known

-- Removing stability admits a string declaration that returns an integer.
example :
    let before : Store := fun _ => some (.string "1")
    let after : Store := fun _ => some (.integer 1)
    let expr := Expr.constant "VERSION"
    infer before expr = some .string ∧
      eval after expr = some (.integer 1) ∧ typeOf (.integer 1) ≠ .string := by
  exact ⟨rfl, rfl, by decide⟩

-- The least set of results covering both observed boolean implementations.
def BooleanResult (v : Value) : Prop := ∃ b : Bool, v = .boolean b

theorem boolean_join (accepts : Value → Prop) :
    (∀ v, BooleanResult v → accepts v) ↔
      accepts (.boolean false) ∧ accepts (.boolean true) := by
  constructor
  · intro h
    exact ⟨h _ ⟨false, rfl⟩, h _ ⟨true, rfl⟩⟩
  · rintro ⟨hf, ht⟩ _ ⟨b, rfl⟩
    cases b
    · exact hf
    · exact ht

end Sigfactory.Reader

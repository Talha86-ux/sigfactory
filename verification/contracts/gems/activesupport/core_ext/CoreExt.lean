namespace Sigfactory.CoreExt

inductive Value where
  | nil
  | falseValue
  | trueValue
  | emptyString
  | spaces
  | text
  | zero
  | time
  | zoned
  | emptyArray
  | filledArray

def blank : Value → Bool
  | .nil | .falseValue | .emptyString | .spaces | .emptyArray => true
  | .trueValue | .text | .zero | .time | .zoned | .filledArray => false

def present (value : Value) : Bool := !blank value

theorem present_negates (value : Value) : present value = !blank value := by
  cases value <;> rfl

def checkTable (rows : List (Value × Bool)) : Bool :=
  rows.all fun (value, observed) => blank value == observed

-- A Postgres datetime is nil, a time, a zoned time, or the float that
-- infinity becomes. blank? is true only for nil, so the guard drops nil
-- and keeps the float. The comparison that follows is not one type.
inductive Datetime where
  | nil
  | time
  | zoned
  | float

def afterBlankGuard : Datetime → Option Datetime
  | .nil => none
  | .time => some .time
  | .zoned => some .zoned
  | .float => some .float

theorem guard_drops_nil : afterBlankGuard .nil = none := rfl

theorem guard_keeps_float : afterBlankGuard .float = some .float := rfl

theorem guard_keeps_zoned : afterBlankGuard .zoned = some .zoned := rfl

inductive Markup where
  | raw
  | safe

def htmlSafe : Markup → Markup := fun _ => .safe

theorem html_safe_is_safe (value : Markup) : htmlSafe value = .safe := rfl

end Sigfactory.CoreExt

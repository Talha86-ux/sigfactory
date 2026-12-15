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

def checkTable (rows : List (Value × Bool)) : Bool :=
  rows.all fun (value, observed) => blank value == observed

end Sigfactory.CoreExt

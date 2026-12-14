import Std

namespace Sigfactory.Formatting

inductive Input where
  | special
  | finite (quarters : Int)
  | nonfinite
  | overflow
  deriving DecidableEq

inductive Outcome where
  | alias
  | integral (value : Int)
  | fractional (tenths : Int)
  | raised
  deriving DecidableEq

-- For an exactly representable multiple of one quarter, scaling by ten
-- gives quarters * 5 / 2. Round a tie away from zero.
def roundTenths (quarters : Int) : Int :=
  let magnitude : Int := (quarters.natAbs * 5 + 1) / 2
  if quarters < 0 then -magnitude else magnitude

def format : Input → Outcome
  | .special => .alias
  | .nonfinite | .overflow => .raised
  | .finite quarters =>
      let tenths := roundTenths quarters
      if tenths % 10 == 0 then .integral (tenths / 10) else .fractional tenths

theorem finite_returns (quarters : Int) : format (.finite quarters) ≠ .raised := by
  simp [format]
  split <;> simp

theorem finite_input_can_overflow : format .overflow = .raised := rfl

def label : Outcome → String
  | .alias => "alias"
  | .integral value => s!"integer {value}"
  | .fractional tenths => s!"tenths {tenths}"
  | .raised => "raised"

end Sigfactory.Formatting

open Sigfactory.Formatting

def main : IO Unit := do
  for quarters in ([-9, -8, -7, -5, -1, 0, 1, 4, 5, 9] : List Int) do
    IO.println s!"{quarters} {label (format (.finite quarters))}"
  for (key, input) in [("alias", Input.special), ("inf", .nonfinite), ("nan", .nonfinite), ("overflow", .overflow)] do
    IO.println s!"{key} {label (format input)}"

import Std

namespace Sigfactory.Parameters

inductive Input where
  | missing | null | blankText | text | falseValue | trueValue | number
  | symbol | date | time | stream | upload | mapping | array
  deriving DecidableEq

def permittedScalar : Input → Bool
  | .missing | .mapping | .array => false
  | _ => true

def present : Input → Bool
  | .missing | .null | .blankText | .falseValue => false
  | _ => true

def expect (value : Input) : Option Input :=
  if permittedScalar value && (present value || value == .falseValue) then some value else none

theorem success_has_scalar (source result : Input) (h : expect source = some result) :
    permittedScalar result = true ∧ result ≠ .null := by
  cases source <;> simp [expect, permittedScalar, present] at h
  all_goals subst result <;> decide

theorem false_is_expected : expect .falseValue = some .falseValue := rfl
theorem nil_is_rejected : expect .null = none := rfl
theorem array_is_rejected : expect .array = none := rfl

def name : Input → String
  | .missing => "missing"
  | .null => "nil"
  | .blankText => "blank"
  | .text => "text"
  | .falseValue => "false"
  | .trueValue => "true"
  | .number => "number"
  | .symbol => "symbol"
  | .date => "date"
  | .time => "time"
  | .stream => "stream"
  | .upload => "upload"
  | .mapping => "hash"
  | .array => "array"

end Sigfactory.Parameters

open Sigfactory.Parameters

def main : IO Unit := do
  for input in [.missing, .null, .blankText, .text, .falseValue, .trueValue, .number, .symbol,
                .date, .time, .stream, .upload, .mapping, .array] do
    IO.println s!"{name input} {if (expect input).isSome then "present" else "raised"}"

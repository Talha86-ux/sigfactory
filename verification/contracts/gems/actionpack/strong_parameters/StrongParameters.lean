import Std

namespace Sigfactory.StrongParameters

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

/-! The alias of the scalar classes, for every application.

`table` is `PERMITTED_SCALAR_TYPES` as the locked source lists it, and
`names` is the alternatives of the alias as the written RBS holds them. -/

/-- How the alias writes one class of the table. `nil` is no result of
`expect`, and RBS writes `true` and `false` as `bool`. -/
def written : String → Option String
  | "NilClass" => none
  | "TrueClass" => some "bool"
  | "FalseClass" => some "bool"
  | name => some ("::" ++ name)

/-- The checker of a written alias: it names every class of the table that a
success can return, and it names nothing else. -/
def accepts (table names : List String) : Bool :=
  table.all (fun c => match written c with
    | none => true
    | some t => names.contains t) &&
  names.all (fun t => table.any (fun c => written c == some t))

/-- An accepted alias is not narrower than the table. -/
theorem accepted_covers (table names : List String) (h : accepts table names = true)
    (c t : String) (hc : c ∈ table) (ht : written c = some t) : t ∈ names := by
  simp only [accepts, Bool.and_eq_true, List.all_eq_true] at h
  have := h.1 c hc
  simp [ht] at this
  exact this

/-- An accepted alias is not wider than the table. -/
theorem accepted_exact (table names : List String) (h : accepts table names = true)
    (t : String) (ht : t ∈ names) : ∃ c, c ∈ table ∧ written c = some t := by
  simp only [accepts, Bool.and_eq_true, List.all_eq_true, List.any_eq_true] at h
  obtain ⟨c, hc, heq⟩ := h.2 t ht
  exact ⟨c, hc, by simpa using heq⟩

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

end Sigfactory.StrongParameters

open Sigfactory.StrongParameters

def main : IO Unit := do
  for input in [.missing, .null, .blankText, .text, .falseValue, .trueValue, .number, .symbol,
                .date, .time, .stream, .upload, .mapping, .array] do
    IO.println s!"{name input} {if (expect input).isSome then "present" else "raised"}"

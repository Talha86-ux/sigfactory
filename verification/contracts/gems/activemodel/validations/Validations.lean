import Names

-- The built-in validators: each one adds an issue of its kind when its
-- column's value fails it, and a record with no issue is valid. The
-- contract gives `validates` one overload for each call the class body
-- makes, so the checker below holds the written overloads to those calls.
namespace Sigfactory.Validations

open Sigfactory.Names

inductive ValidationIssue where
  | blank | tooLong | invalid | taken
  deriving DecidableEq

def validationIssues (present : Bool) (length maximum : Nat) (formatMatches taken : Bool) : List ValidationIssue :=
  (if present then [] else [.blank]) ++ (if length > maximum then [.tooLong] else []) ++
  (if formatMatches then [] else [.invalid]) ++ (if taken then [.taken] else [])

theorem a_record_that_meets_every_validator_has_no_issue (length maximum : Nat) (fits : length ≤ maximum) :
    validationIssues true length maximum true false = [] := by
  simp [validationIssues, Nat.not_lt.mpr fits]

theorem excessive_length_is_reported (length maximum : Nat) (excess : length > maximum) :
    .tooLong ∈ validationIssues true length maximum true false := by
  simp [validationIssues, excess]

/-- The options the contract types. -/
def known : List String := ["presence", "uniqueness", "length", "format"]

/-- The type that the signatures give a column's reader. -/
def readerOf (readers : List (String × String)) (field : String) : Option String :=
  (readers.find? (fun entry => entry.1 == field)).map (·.2)

/-- Whether one overload validates a nullable string column with options
the contract types. -/
def typedCall (readers : List (String × String)) (call : String × List String) : Bool :=
  readerOf readers call.1 == some "::String?" && !call.2.isEmpty && call.2.all (known.contains ·)

/-- Whether the written overloads are the calls of the class body: each
written one is a call and a typed one, and each call is written. -/
def validated (written calls : List (String × List String)) (readers : List (String × String)) : Bool :=
  written.all (fun overload => calls.contains overload && typedCall readers overload) &&
    calls.all (written.contains ·)

/-- An overload that passes the check is on a nullable string column. -/
theorem written_overloads_are_on_string_columns (written calls : List (String × List String))
    (readers : List (String × String)) (checked : validated written calls readers = true)
    (overload : String × List String) (member : overload ∈ written) :
    readerOf readers overload.1 = some "::String?" := by
  simp [validated, typedCall] at checked
  exact (checked.1 overload.1 overload.2 member).2.1.1

/-- A call of the class body that is not written does not pass. -/
theorem a_call_left_out_is_refused (written calls : List (String × List String))
    (readers : List (String × String)) (call : String × List String)
    (member : call ∈ calls) (missing : call ∉ written) : validated written calls readers = false := by
  cases h : validated written calls readers
  · rfl
  · simp [validated] at h
    exact absurd (h.2 call.1 call.2 member) missing

/-! The checker over 60 fields compares each written overload with every
call and looks each field up among the readers: thousands of string
comparisons, which the kernel makes byte by byte. A certificate proves
`validated` by deciding `validatedKey`, the same checker over the
numbers of the field names, which decides the same (`validated_keyed`). -/

/-- A call with its field as a number. -/
def keyCall (call : String × List String) : Nat × List String := (key call.1, call.2)

theorem keyCall_inj : ∀ a b, keyCall a = keyCall b → a = b := by
  intro (f₁, o₁) (f₂, o₂) h
  simp only [keyCall, Prod.mk.injEq] at h
  rw [key_inj h.1, h.2]

/-- `typedCall` over the numbers of the field names. -/
def typedCallKey (readers : List (Nat × String)) (call : Nat × List String) : Bool :=
  lookupKey readers call.1 == some "::String?" && !call.2.isEmpty && call.2.all (known.contains ·)

/-- `validated` over the numbers of the field names. -/
def validatedKey (written calls : List (Nat × List String)) (readers : List (Nat × String)) : Bool :=
  written.all (fun overload => calls.contains overload && typedCallKey readers overload) &&
    calls.all (written.contains ·)

theorem keyCall_fst (call : String × List String) : (keyCall call).1 = key call.1 := rfl
theorem keyCall_snd (call : String × List String) : (keyCall call).2 = call.2 := rfl

theorem validated_keyed (written calls : List (String × List String)) (readers : List (String × String)) :
    validatedKey (written.map keyCall) (calls.map keyCall) (keyed readers) = validated written calls readers := by
  simp only [validatedKey, validated, List.all_map, Function.comp_def, contains_map_inj keyCall_inj,
    typedCallKey, typedCall, keyCall_fst, keyCall_snd, lookupKey_keyed, readerOf, lookup]

end Sigfactory.Validations

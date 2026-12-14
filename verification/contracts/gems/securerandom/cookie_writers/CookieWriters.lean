import Std

namespace Sigfactory.CookieWriters

def hexDigits : List Nat → List Nat
  | [] => []
  | byte :: tail => byte / 16 :: byte % 16 :: hexDigits tail

theorem hex_length (bytes : List Nat) : (hexDigits bytes).length = 2 * bytes.length := by
  induction bytes with
  | nil => rfl
  | cons byte bytes ih =>
    simp only [hexDigits, List.length_cons, ih]
    omega

theorem hex_digits_bounded (bytes : List Nat) (valid : ∀ b ∈ bytes, b < 256) :
    ∀ digit ∈ hexDigits bytes, digit < 16 := by
  induction bytes with
  | nil => simp [hexDigits]
  | cons byte tail ih =>
    intro digit present
    simp only [hexDigits, List.mem_cons] at present
    rcases present with rfl | rfl | present
    · have bound := valid byte (List.mem_cons_self)
      omega
    · exact Nat.mod_lt _ (by decide)
    · exact ih (fun b member => valid b (List.mem_cons_of_mem _ member)) digit present

/-- The checker of the lengths the conformance measured: for each count of
bytes, the length of the hex text that the model gives for that many bytes. -/
def checkLengths (rows : List (Nat × Nat)) : Bool :=
  rows.all fun (bytes, length) => (hexDigits (List.replicate bytes 0)).length == length

/-- An accepted row has two digits for each byte. -/
theorem accepted_lengths_double (rows : List (Nat × Nat)) (h : checkLengths rows = true) :
    ∀ row ∈ rows, row.2 = 2 * row.1 := by
  intro row member
  simp only [checkLengths, List.all_eq_true] at h
  have := h row member
  simp only [beq_iff_eq, hex_length, List.length_replicate] at this
  omega

inductive CachedValue where
  | missing | blankString | nonblankString | nonblankOther
  deriving DecidableEq

def issue : CachedValue → CachedValue
  | .missing | .blankString => .nonblankString
  | existing => existing

theorem issuer_returns_string (existing : CachedValue) (onlyStrings : existing ≠ .nonblankOther) :
    issue existing = .nonblankString := by
  cases existing <;> simp_all [issue]

theorem legacy_value_refutes_unconditional_string :
    issue .nonblankOther ≠ .nonblankString := by decide

/-! The return type of `SecureRandom.hex`, for every application.

`observed` is the class the conformance saw a fresh value have, and
`written` is the return type as the written RBS holds it. The formatter
yields a string of hex digits, so an accepted pair names that string and
nothing else. -/

/-- The checker of a written return type: the conformance saw a string, and
the RBS says the method returns that string. -/
def accepts (observed written : String) : Bool :=
  observed == "String" && written == "::String"

/-- An accepted pair names the string the formatter returns, on both sides. -/
theorem accepted_names_the_string (observed written : String) (h : accepts observed written = true) :
    observed = "String" ∧ written = "::" ++ observed := by
  simp only [accepts, Bool.and_eq_true, beq_iff_eq] at h
  obtain ⟨ho, hw⟩ := h
  exact ⟨ho, by simp [ho, hw]⟩

end Sigfactory.CookieWriters

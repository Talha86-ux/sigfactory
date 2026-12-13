import Std

namespace Sigfactory.CookieWriter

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

end Sigfactory.CookieWriter

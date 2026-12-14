import Std

namespace Sigfactory.GlobalId

def alphabet : List Char :=
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".toList

def digit (index : Nat) : Char := (alphabet[index % 64]?).getD 'A'

def encode : List Nat → List Char
  | a :: b :: c :: remaining =>
    digit (a / 4) :: digit (a % 4 * 16 + b / 16) ::
      digit (b % 16 * 4 + c / 64) :: digit c :: encode remaining
  | [a, b] => [digit (a / 4), digit (a % 4 * 16 + b / 16), digit (b % 16 * 4)]
  | [a] => [digit (a / 4), digit (a % 4 * 16)]
  | [] => []

def parameter (asciiUri : String) : List Char :=
  encode (asciiUri.toList.map Char.toNat)

theorem padding_ne_digit (index : Nat) : '=' ≠ digit index := by
  cases found : alphabet[index % 64]? with
  | none => simp [digit, found]
  | some char =>
    simp only [digit, found, Option.getD_some]
    intro equal
    have absent : '=' ∉ alphabet := by decide
    exact absent (equal ▸ List.mem_of_getElem? found)

theorem encode_has_no_padding : (bytes : List Nat) → '=' ∉ encode bytes
  | [] => by simp [encode]
  | [_] => by simp [encode, padding_ne_digit]
  | [_, _] => by simp [encode, padding_ne_digit]
  | _ :: _ :: _ :: remaining => by simp [encode, padding_ne_digit, encode_has_no_padding remaining]

theorem rejects_padding_in_single_byte : parameter "f" ≠ "Zg==".toList := by decide

theorem url_alphabet_uses_dash : encode [248] = ['-', 'A'] := by decide

theorem url_alphabet_uses_underscore : encode [252] = ['_', 'A'] := by decide

/-- Whether a parameter that a run saw is the model's encoding of its URI. -/
def checkParameter (asciiUri token : String) : Bool :=
  parameter asciiUri == token.toList

/-- A kind of value that one of the typed methods gave in a run, or that a
written return type takes. -/
inductive Kind where
  | gid
  | text
  | texts
  | none
  deriving DecidableEq, Repr

/-- Whether a written return type takes each kind that a run saw, and no
kind that the run did not see. -/
def checkKinds (written seen : List Kind) : Bool :=
  seen.all (written.contains ·) && written.all (seen.contains ·)

/-- A return type with no nil is refused for a method that gave nil. -/
theorem nil_must_be_written : checkKinds [.gid] [.gid, .none] = false := by decide

/-- A return type with a kind that no call gave is refused. -/
theorem unseen_kind_is_refused : checkKinds [.text, .texts] [.text] = false := by decide

/-- A return type that is accepted takes every kind the run saw. -/
theorem accepted_takes_each_seen (written seen : List Kind) (kind : Kind)
    (accepted : checkKinds written seen = true) (found : kind ∈ seen) : kind ∈ written := by
  simp only [checkKinds, Bool.and_eq_true, List.all_eq_true] at accepted
  simpa using accepted.1 kind found

end Sigfactory.GlobalId

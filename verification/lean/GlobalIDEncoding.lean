import Std

namespace Sigfactory.GlobalIDEncoding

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

end Sigfactory.GlobalIDEncoding

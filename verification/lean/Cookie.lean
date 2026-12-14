import Std

namespace Sigfactory.Cookie

inductive Value where
  | missing | text | number | boolean | object
  deriving DecidableEq

inductive Origin where
  | header : Option String → Origin
  | stored : Value → Origin

def read : Origin → Value
  | .header none => .missing
  | .header (some _) => .text
  | .stored value => value

def headerContract (value : Value) : Bool :=
  value == .text || value == .missing

def jarContract (_ : Value) : Bool := true

theorem header_read_admitted (parsed : Option String) :
    headerContract (read (.header parsed)) = true := by
  cases parsed <;> rfl

theorem stored_read_admitted (value : Value) :
    jarContract (read (.stored value)) = true := rfl

theorem header_contract_rejects_a_same_request_write :
    headerContract (read (.stored .number)) = false := rfl

theorem checked_values (wire absent raw roundTrip signed encrypted invalid : Value) :
    (wire, absent, raw, roundTrip, signed, encrypted, invalid) =
      (.text, .missing, .number, .text, .boolean, .object, .missing) →
    headerContract wire && headerContract absent && headerContract roundTrip &&
      !headerContract raw && jarContract signed && jarContract encrypted && jarContract invalid := by
  intro conformance
  cases conformance
  decide

end Sigfactory.Cookie

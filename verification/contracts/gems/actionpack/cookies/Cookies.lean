import Std

namespace Sigfactory.Cookies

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

/-! The cookie signatures, for every application.

`observed` holds the value kinds and runtime jar class names that the
conformance saw, and `written` holds the return types as the written RBS
declares them. -/

structure Observed where
  wire : Value
  absent : Value
  raw : Value
  roundTrip : Value
  signed : Value
  encrypted : Value
  invalid : Value
  jarClass : Option String
  permanentClass : Option String
  signedClass : Option String
  encryptedClass : Option String
  permanentSignedClass : Option String
  deriving DecidableEq

structure Written where
  requestCookies : Option String
  requestCookieJar : Option String
  controllerCookies : Option String
  cookieJarRead : Option String
  abstractJarRead : Option String
  permanent : Option String
  signed : Option String
  encrypted : Option String
  deriving DecidableEq

def qualifiedMatch (observed written : Option String) : Bool :=
  match observed, written with
  | some c, some t => !c.isEmpty && t == "::" ++ c
  | _, _ => false

/-- The checker of written cookie signatures against conformance observations:
the observed values satisfy the header and jar contracts, the runtime jar
classes are present and consistent, and every written RBS return type matches
what the model and observations allow. -/
def accepts (observed : Observed) (written : Written) : Bool :=
  headerContract observed.wire &&
  headerContract observed.absent &&
  headerContract observed.roundTrip &&
  !headerContract observed.raw &&
  jarContract observed.signed &&
  jarContract observed.encrypted &&
  jarContract observed.invalid &&
  (observed.permanentSignedClass == observed.signedClass) &&
  (written.requestCookies == some "::Hash[::String, ::String?]") &&
  (written.cookieJarRead == some "top") &&
  (written.abstractJarRead == some "top") &&
  qualifiedMatch observed.jarClass written.requestCookieJar &&
  qualifiedMatch observed.jarClass written.controllerCookies &&
  qualifiedMatch observed.permanentClass written.permanent &&
  qualifiedMatch observed.signedClass written.signed &&
  qualifiedMatch observed.encryptedClass written.encrypted

theorem accepted_observations (observed : Observed) (written : Written)
    (h : accepts observed written = true) :
    headerContract observed.wire = true ∧
    headerContract observed.absent = true ∧
    headerContract observed.roundTrip = true ∧
    headerContract observed.raw = false ∧
    jarContract observed.signed = true ∧
    jarContract observed.encrypted = true ∧
    jarContract observed.invalid = true := by
  simp only [accepts, Bool.and_eq_true, Bool.not_eq_true'] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, _⟩, _⟩, _⟩, _⟩, _⟩, _⟩, _⟩, _⟩, _⟩ := h
  exact ⟨h1, h2, h3, h4, h5, h6, h7⟩

theorem accepted_value_types (observed : Observed) (written : Written)
    (h : accepts observed written = true) :
    written.requestCookies = some "::Hash[::String, ::String?]" ∧
    written.cookieJarRead = some "top" ∧
    written.abstractJarRead = some "top" := by
  simp only [accepts, Bool.and_eq_true, beq_iff_eq] at h
  exact ⟨h.1.1.1.1.1.1.1.2, h.1.1.1.1.1.1.2, h.1.1.1.1.1.2⟩

theorem qualifiedMatch_eq (o w : Option String) (h : qualifiedMatch o w = true) :
    ∃ c, o = some c ∧ !c.isEmpty = true ∧ w = some ("::" ++ c) := by
  cases o with
  | none => simp [qualifiedMatch] at h
  | some c =>
    cases w with
    | none => simp [qualifiedMatch] at h
    | some t =>
      simp only [qualifiedMatch, Bool.and_eq_true, beq_iff_eq] at h
      exact ⟨c, rfl, h.1, congrArg some h.2⟩

theorem accepted_jar_classes (observed : Observed) (written : Written)
    (h : accepts observed written = true) :
    (∃ c, observed.jarClass = some c ∧ !c.isEmpty = true ∧
      written.requestCookieJar = some ("::" ++ c) ∧
      written.controllerCookies = some ("::" ++ c)) ∧
    (∃ c, observed.permanentClass = some c ∧ !c.isEmpty = true ∧
      written.permanent = some ("::" ++ c)) ∧
    (∃ c, observed.signedClass = some c ∧ !c.isEmpty = true ∧
      observed.permanentSignedClass = some c ∧
      written.signed = some ("::" ++ c)) ∧
    (∃ c, observed.encryptedClass = some c ∧ !c.isEmpty = true ∧
      written.encrypted = some ("::" ++ c)) := by
  simp only [accepts, Bool.and_eq_true, beq_iff_eq] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨_, hps⟩, _⟩, _⟩, _⟩, h1⟩, h2⟩, h3⟩, h4⟩, h5⟩ := h
  obtain ⟨j, hj, hjne, hrj⟩ := qualifiedMatch_eq _ _ h1
  obtain ⟨j', hj', _, hcj⟩ := qualifiedMatch_eq _ _ h2
  have hjeq : j' = j := Option.some.inj (hj'.symm.trans hj)
  subst j'
  obtain ⟨p, hp, hpne, hwp⟩ := qualifiedMatch_eq _ _ h3
  obtain ⟨s, hs, hsne, hws⟩ := qualifiedMatch_eq _ _ h4
  obtain ⟨e, he, hene, hwe⟩ := qualifiedMatch_eq _ _ h5
  exact ⟨⟨j, hj, hjne, hrj, hcj⟩, ⟨p, hp, hpne, hwp⟩,
    ⟨s, hs, hsne, hps.trans hs, hws⟩, ⟨e, he, hene, hwe⟩⟩

end Sigfactory.Cookies

-- What `redirect_to` does: it assigns the status and the location to the
-- response and returns the status, the flash takes its own keys, and a
-- symbol destination is a named route with no required parts.
namespace Sigfactory.Redirects

structure Response where
  status : Nat
  location : String
  body : String
  deriving DecidableEq

def redirect (performed : Bool) (target : String) (status : Nat) : Option (Nat × Response) :=
  if performed then none else some (status, ⟨status, target, ""⟩)

theorem normal_return_sets_status (performed : Bool) (location : String) (status : Nat)
    (code : Nat) (response : Response)
    (outcome : redirect performed location status = some (code, response)) :
    code = response.status ∧ response.location = location ∧ response.body = "" := by
  cases performed <;> simp [redirect] at outcome
  rcases outcome with ⟨rfl, rfl⟩
  exact ⟨rfl, rfl, rfl⟩

theorem no_second_redirect (location : String) (status : Nat) :
    redirect true location status = none := rfl

/-- A redirect assigns any status it is given, also one outside 300 to 399,
    which the default check of `assert_redirected_to` then refuses. -/
theorem assignment_takes_any_status :
    (redirect false "/records" 200).isSome = true := by decide

/-- The checker of one observed redirect: a first redirect to the target
    with this status returned `code`, and left that status, the target, and
    an empty body on the response. -/
def checkRedirect (status code : Nat) : Bool :=
  decide (redirect false "/records" status = some (code, ⟨status, "/records", ""⟩))

theorem accepted_redirect_returns_its_status (status code : Nat)
    (h : checkRedirect status code = true) : code = status := by
  simp [checkRedirect, redirect] at h
  exact h.symm

/-- The option keys a redirect hands on to the response, once the flash took its own. -/
def responseKeys (flashTypes : List String) (keys : List String) : List String :=
  keys.filter fun key => !(flashTypes.contains key) && key != "flash"

theorem flash_keys_never_reach_response (flashTypes keys : List String) (key : String)
    (member : key ∈ responseKeys flashTypes keys) : key ∉ flashTypes ∧ key ≠ "flash" := by
  simp [responseKeys] at member
  exact ⟨by simpa using member.2.1, member.2.2⟩

/-- A symbol destination is that route's url helper, and only when the draw
    named the route with no required parts. A symbol Rails would send to a
    helper that needs arguments is left out, so it is refused here too. -/
def namedUrl (routes : List String) (name : String) : Option String :=
  if routes.contains name then some (name ++ "_url") else none

theorem known_symbol_is_its_url_helper :
    namedUrl ["root"] "root" = some "root_url" := by decide

theorem unknown_symbol_is_refused :
    namedUrl ["root"] "missing" = none := by decide

theorem required_route_is_not_a_symbol_destination :
    namedUrl ["root"] "user" = none := by decide

/-! The symbol destinations of a redirect, for every application.

`rows` is what the route conformance observed of each path helper: the
number of parts it requires, and whether the contract left it untyped.
`written` is the symbols that the written alias names. -/

/-- One path helper the route conformance observed. -/
structure PathHelper where
  name : String
  required : Nat
  unresolved : Bool

/-- The form of a symbol the contract writes for a helper: a lower-case letter
or an underscore, then letters, digits, or underscores. A helper whose stem
has another form never becomes a destination. -/
def plainName : List Char → Bool
  | [] => false
  | c :: rest => (c.isLower || c == '_') && rest.all fun d => d.isAlphanum || d == '_'

/-- The symbol that redirects to this helper, when there is one: a path
helper with no required part, which the contract typed, with a plain name. -/
def destination (row : PathHelper) : Option String :=
  let chars := row.name.toList
  let stem := chars.take (chars.length - 5)
  if row.required == 0 && !row.unresolved && "_path".toList.isSuffixOf chars && plainName stem
  then some (String.ofList stem) else none

/-- The symbols the observation allows, in the order of the rows. -/
def destinations (rows : List PathHelper) : List String := rows.filterMap destination

/-- Both lists name the same symbols, whatever their order, as it reads:
the checker `sameNames` is equal to it (`sameNames_eq_plain`). -/
def sameNamesPlain (listed written : List String) : Bool :=
  listed.all (fun s => written.contains s) && written.all (fun s => listed.contains s)

/-! The kernel compares two strings byte by byte through their UTF-8
encoding, and a long list of names takes thousands of comparisons. Two
numbers compare at once. So the checker compares the number of each name
(`key`), which is one to one with the name (`key_inj`), and Lean proves
that it decides the same as the plain checker. -/

/-- The bijective base-257 numeral of a list of bytes: each byte is a digit
from 1 to 256, the first byte the lowest. -/
def numeral : List UInt8 → Nat
  | [] => 0
  | b :: bs => numeral bs * 257 + (b.toNat + 1)

theorem numeral_inj : ∀ {l₁ l₂ : List UInt8}, numeral l₁ = numeral l₂ → l₁ = l₂
  | [], [], _ => rfl
  | [], _ :: _, h => by simp [numeral] at h
  | _ :: _, [], h => by simp [numeral] at h
  | b₁ :: bs₁, b₂ :: bs₂, h => by
    simp only [numeral] at h
    have := b₁.toNat_lt
    have := b₂.toNat_lt
    have hb : b₁.toNat = b₂.toNat := by omega
    rw [numeral_inj (by omega : numeral bs₁ = numeral bs₂), UInt8.toNat_inj.mp hb]

/-- A name as a number: the numeral of its UTF-8 bytes. -/
def key (s : String) : Nat := numeral s.toByteArray.data.toList

theorem key_inj {s t : String} (h : key s = key t) : s = t := by
  apply String.toByteArray_inj.mp
  have := numeral_inj h
  cases hs : s.toByteArray; cases ht : t.toByteArray
  simp_all [key]

theorem key_beq (s t : String) : (key s == key t) = (s == t) := by
  by_cases h : s = t
  · subst h; simp
  · have : key s ≠ key t := fun e => h (key_inj e)
    rw [beq_eq_false_iff_ne.mpr this, beq_eq_false_iff_ne.mpr h]

theorem contains_key (names : List String) (name : String) :
    (names.map key).contains (key name) = names.contains name := by
  induction names with
  | nil => rfl
  | cons head rest ih => simp only [List.map_cons, List.contains_cons, ih, key_beq]

/-- `sameNamesPlain`, with the names compared by their numbers. -/
def sameNames (listed written : List String) : Bool :=
  let listedKeys := listed.map key
  let writtenKeys := written.map key
  listedKeys.all (fun s => writtenKeys.contains s) && writtenKeys.all (fun s => listedKeys.contains s)

theorem sameNames_eq_plain (listed written : List String) :
    sameNames listed written = sameNamesPlain listed written := by
  simp only [sameNames, sameNamesPlain, List.all_map, Function.comp_def, contains_key]

/-- The checker of the written alias of destinations: it names every symbol
that the observed helpers allow, and nothing else. -/
def acceptsSymbols (rows : List PathHelper) (written : List String) : Bool :=
  sameNames (destinations rows) written

theorem accepted_symbols_cover (rows : List PathHelper) (written : List String)
    (h : acceptsSymbols rows written = true) (s : String) (hs : s ∈ destinations rows) :
    s ∈ written := by
  simp only [acceptsSymbols, sameNames_eq_plain, sameNamesPlain, Bool.and_eq_true, List.all_eq_true] at h
  have := h.1 s hs
  simpa using this

theorem accepted_symbols_exact (rows : List PathHelper) (written : List String)
    (h : acceptsSymbols rows written = true) (s : String) (hs : s ∈ written) :
    s ∈ destinations rows := by
  simp only [acceptsSymbols, sameNames_eq_plain, sameNamesPlain, Bool.and_eq_true, List.all_eq_true] at h
  have := h.2 s hs
  simpa using this

theorem destination_needs_no_part (row : PathHelper) (s : String)
    (h : destination row = some s) : row.required = 0 ∧ row.unresolved = false := by
  unfold destination at h
  dsimp only at h
  split at h
  · rename_i c
    simp at c
    exact ⟨c.1.1.1, by simpa using c.1.1.2⟩
  · simp at h

theorem accepted_symbol_is_url_helper (rows : List PathHelper) (written : List String)
    (h : acceptsSymbols rows written = true) (s : String) (hs : s ∈ written) :
    namedUrl (destinations rows) s = some (s ++ "_url") := by
  have := accepted_symbols_exact rows written h s hs
  simp [namedUrl, this]

theorem root_is_a_destination :
    acceptsSymbols [⟨"root_path", 0, false⟩, ⟨"user_path", 1, false⟩] ["root"] = true := by decide


/-! The keywords of a redirect, for every application.

`flashTypes` is the list the locked source gives the flash, and `written` is
the keywords of one written signature: the options hash, or an overload that
takes them as keywords. -/

/-- One keyword as the written RBS holds it. -/
structure Keyword where
  name : String
  optional : Bool
  type : String
  deriving DecidableEq

/-- What a redirect takes: the two options of the response, one keyword for
each flash type, and `flash`. A flash type takes any value, because the flash
stores what it is given. The types of `status` and `allow_other_host` are the
contract's own: Rack accepts an Integer or a Symbol as a status. -/
def takenKeywords (flashTypes : List String) : List Keyword :=
  [⟨"status", true, "redirect_status"⟩, ⟨"allow_other_host", true, "boolish"⟩] ++
  flashTypes.map (fun t => ⟨t, true, "untyped"⟩) ++
  [⟨"flash", true, "::Hash[untyped, untyped]"⟩]

/-- The checker of the written keywords: it names every keyword a redirect
takes, with its type, and nothing else. -/
def acceptsKeywords (flashTypes : List String) (written : List Keyword) : Bool :=
  (takenKeywords flashTypes).all (fun k => written.contains k) &&
  written.all (fun k => (takenKeywords flashTypes).contains k)

theorem accepted_keywords_cover (flashTypes : List String) (written : List Keyword)
    (h : acceptsKeywords flashTypes written = true) (k : Keyword)
    (hk : k ∈ takenKeywords flashTypes) : k ∈ written := by
  simp only [acceptsKeywords, Bool.and_eq_true, List.all_eq_true] at h
  simpa using h.1 k hk

theorem accepted_keywords_exact (flashTypes : List String) (written : List Keyword)
    (h : acceptsKeywords flashTypes written = true) (k : Keyword)
    (hk : k ∈ written) : k ∈ takenKeywords flashTypes := by
  simp only [acceptsKeywords, Bool.and_eq_true, List.all_eq_true] at h
  simpa using h.2 k hk

/-- Of the keywords an accepted signature writes, only the two options of the
response reach the response. The flash types and `flash` stay with the flash. -/
theorem accepted_keywords_reach_response (flashTypes : List String) (written : List Keyword)
    (h : acceptsKeywords flashTypes written = true) (key : String)
    (reaches : key ∈ responseKeys flashTypes (written.map (·.name))) :
    key = "status" ∨ key = "allow_other_host" := by
  simp [responseKeys] at reaches
  obtain ⟨⟨k, hk, rfl⟩, hflash, hkey⟩ := reaches
  have taken := accepted_keywords_exact flashTypes written h k hk
  simp [takenKeywords] at taken
  rcases taken with rfl | rfl | ⟨a, ha, rfl⟩ | rfl
  · exact Or.inl rfl
  · exact Or.inr rfl
  · exact absurd ha hflash
  · exact absurd rfl hkey

theorem alert_and_notice_are_flash_keywords :
    acceptsKeywords ["alert", "notice"]
      [⟨"status", true, "redirect_status"⟩, ⟨"allow_other_host", true, "boolish"⟩,
       ⟨"notice", true, "untyped"⟩, ⟨"alert", true, "untyped"⟩,
       ⟨"flash", true, "::Hash[untyped, untyped]"⟩] = true := by decide

theorem a_keyword_that_lost_its_type_is_refused :
    acceptsKeywords ["alert", "notice"]
      [⟨"status", true, "redirect_status"⟩, ⟨"allow_other_host", true, "boolish"⟩,
       ⟨"notice", true, "untyped"⟩, ⟨"flash", true, "::Hash[untyped, untyped]"⟩] = false := by decide

end Sigfactory.Redirects

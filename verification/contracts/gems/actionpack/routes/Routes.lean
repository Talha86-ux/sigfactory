namespace Sigfactory.Routes

abbrev Helper := String × List String × Bool
abbrev Shape := Nat × Bool × List String × List String

def plural (name : String) (actions : List String) : List Helper :=
  let single := (name.dropEnd 1).toString
  actions.flatMap fun action =>
    if action == "index" || action == "create" then [(name ++ "_path", [], true)]
    else if action == "new" then [("new_" ++ single ++ "_path", [], true)]
    else if action == "edit" then [("edit_" ++ single ++ "_path", ["id"], true)]
    else [(single ++ "_path", ["id"], true)]

def member (resource action : String) : Helper :=
  (action ++ "_" ++ (resource.dropEnd 1).toString ++ "_path", ["id"], true)

def nested (parent inner : String) (actions : List String) : List Helper :=
  let single := (parent.dropEnd 1).toString
  let name := single ++ "_" ++ inner ++ "_path"
  actions.map fun a =>
    let start := if a == "new" then "new_" else if a == "edit" then "edit_" else ""
    (start ++ name, [single ++ "_id"], true)

def sameCases [DecidableEq α] (expected observed : List α) : Bool :=
  expected.all observed.contains && observed.all expected.contains && decide observed.Nodup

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

theorem contains_map_inj [DecidableEq α] [DecidableEq β] {f : α → β}
    (inj : ∀ a b, f a = f b → a = b) (names : List α) (name : α) :
    (names.map f).contains (f name) = names.contains name := by
  induction names with
  | nil => rfl
  | cons head rest ih =>
    simp only [List.map_cons, List.contains_cons, ih]
    by_cases h : name = head
    · subst h; simp
    · have : f name ≠ f head := fun e => h (inj _ _ e)
      rw [beq_eq_false_iff_ne.mpr this, beq_eq_false_iff_ne.mpr h]

/-- `sameCases` decides the same on the images of an injective map. -/
theorem sameCases_map [DecidableEq α] [DecidableEq β] {f : α → β}
    (inj : ∀ a b, f a = f b → a = b) (expected observed : List α) :
    sameCases (expected.map f) (observed.map f) = sameCases expected observed := by
  have nodup : (observed.map f).Nodup ↔ observed.Nodup := by
    unfold List.Nodup
    rw [List.pairwise_map]
    constructor <;> intro h <;> refine h.imp ?_ <;> intro a b hab
    · exact fun e => hab (congrArg f e)
    · exact fun e => hab (inj _ _ e)
  simp only [sameCases, List.all_map, Function.comp_def, contains_map_inj inj, nodup]

theorem map_key_inj : ∀ {l₁ l₂ : List String}, l₁.map key = l₂.map key → l₁ = l₂
  | [], [], _ => rfl
  | [], _ :: _, h => by simp at h
  | _ :: _, [], h => by simp at h
  | _ :: _, _ :: _, h => by
    simp only [List.map_cons, List.cons.injEq] at h
    rw [key_inj h.1, map_key_inj h.2]

/-- A helper with its names as numbers. -/
def helperKey (helper : Helper) : Nat × List Nat × Bool :=
  (key helper.1, helper.2.1.map key, helper.2.2)

def queryKeyAllowed (route : Helper) (key : String) : Bool :=
  !route.2.1.contains key && key != "anchor" && key != "format"

def shapes (route : Helper) (queryKeys : List String := []) : List Shape :=
  let (_, keys, formatSegment) := route
  let query := queryKeys.filter (queryKeyAllowed route)
  let options := "anchor" :: query
  let named := "anchor" :: "format" :: query
  [(keys.length, formatSegment, [], options), (keys.length, false, ["format"], options)] ++
    if keys.isEmpty then [] else [(0, false, keys, named)]

def accepts (shape : Shape) (positional : Nat) (keywords : List String) : Bool :=
  let (required, optional, needed, permitted) := shape
  decide (required ≤ positional ∧ positional ≤ required + optional.toNat) &&
    needed.all keywords.contains && keywords.all (needed ++ permitted).contains

theorem format_alone_does_not_fill_a_required_key
    (name key : String) (remaining : List String) (formatSegment : Bool)
    (notFormat : key ≠ "format") :
    (shapes (name, key :: remaining, formatSegment)).any (fun s => accepts s 0 ["format"]) = false := by
  simp [shapes, accepts, notFormat]

theorem query_key_cannot_replace_a_required_path_key (route : Helper) (key : String)
    (required : route.2.1.contains key = true) : queryKeyAllowed route key = false := by
  unfold queryKeyAllowed
  rw [required]
  rfl

theorem same_name_can_be_query_key_without_path_key :
    queryKeyAllowed ("search_path", [], true) "id" = true := rfl

theorem member_can_use_path_keyword :
    (shapes (member "parcels" "close")).any (fun s => accepts s 0 ["id", "format"]) = true := by decide

theorem root_has_no_positional_format :
    (shapes ("root_path", [], false)).any (fun s => accepts s 1 []) = false := by decide



theorem helperKey_inj : ∀ a b, helperKey a = helperKey b → a = b := by
  intro ⟨n₁, k₁, b₁⟩ ⟨n₂, k₂, b₂⟩ h
  simp only [helperKey, Prod.mk.injEq] at h
  obtain ⟨hn, hk, hb⟩ := h
  have : k₁ = k₂ := map_key_inj hk
  rw [key_inj hn, this, hb]
end Sigfactory.Routes

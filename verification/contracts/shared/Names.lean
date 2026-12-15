/-! Names as numbers, for the checkers of the certificates.

The kernel compares two strings byte by byte through their UTF-8
encoding, at about 0.15 ms a byte, so a checker that looks a long list of
names up in another one is quadratic in string comparisons. Two numbers
compare at once. So a checker compares the number of each name (`key`),
which is one to one with the name (`key_inj`), and its model proves with
the lemmas here that it decides the same as the plain checker over the
names. A model imports this file with `import Names`; the build puts it
ahead of the model (verification/contracts/contracts.rb, `Contracts.models`). -/
namespace Sigfactory.Names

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

/-- A one to one map is one to one on lists. -/
theorem map_inj {f : α → β} (inj : ∀ a b, f a = f b → a = b) :
    ∀ {l₁ l₂ : List α}, l₁.map f = l₂.map f → l₁ = l₂
  | [], [], _ => rfl
  | [], _ :: _, h => by simp at h
  | _ :: _, [], h => by simp at h
  | _ :: _, _ :: _, h => by
    simp only [List.map_cons, List.cons.injEq] at h
    rw [inj _ _ h.1, map_inj inj h.2]

theorem map_key_inj {l₁ l₂ : List String} (h : l₁.map key = l₂.map key) : l₁ = l₂ :=
  map_inj (fun _ _ e => key_inj e) h

/-- `contains` decides the same on the images of a one to one map. -/
theorem contains_map_inj [BEq α] [LawfulBEq α] [BEq β] [LawfulBEq β] {f : α → β}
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

theorem contains_key (names : List String) (name : String) :
    (names.map key).contains (key name) = names.contains name :=
  contains_map_inj (fun _ _ h => key_inj h) names name

/-- The value of the first entry with this name. -/
def lookup (entries : List (String × γ)) (name : String) : Option γ :=
  (entries.find? (fun entry => entry.1 == name)).map (·.2)

/-- `lookup` over the numbers of the names. -/
def lookupKey (entries : List (Nat × γ)) (name : Nat) : Option γ :=
  (entries.find? (fun entry => entry.1 == name)).map (·.2)

/-- The entries with their names as numbers. -/
def keyed (entries : List (String × γ)) : List (Nat × γ) :=
  entries.map fun entry => (key entry.1, entry.2)

theorem lookupKey_keyed (entries : List (String × γ)) (name : String) :
    lookupKey (keyed entries) (key name) = lookup entries name := by
  simp only [lookupKey, lookup, keyed, List.find?_map, Option.map_map]
  congr 1
  · congr 1; funext entry; simp [Function.comp, key_beq]

end Sigfactory.Names

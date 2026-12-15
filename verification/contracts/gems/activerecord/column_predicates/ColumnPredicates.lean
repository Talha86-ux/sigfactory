import Std

-- Column predicates (`name?`) and dirty predicates (`name_changed?`,
-- `name_previously_changed?`, `saved_change_to_name?`,
-- `will_save_change_to_name?`) on an Active Record model each return a
-- Bool. The checker below holds the written signatures to those
-- overloads for every predicate the contract emitted.
namespace Sigfactory.ColumnPredicates

inductive ColumnValue where
  | absent
  | zero
  | nonzero
  | blankText
  | text
  deriving DecidableEq

/-- What Active Record's `column?` returns for each kind of value. -/
def queryPredicate : ColumnValue → Bool
  | .absent => false
  | .zero => false
  | .blankText => false
  | .nonzero => true
  | .text => true

theorem nil_and_zero_and_blank_are_false :
    queryPredicate .absent = false ∧ queryPredicate .zero = false ∧ queryPredicate .blankText = false :=
  ⟨rfl, rfl, rfl⟩

/-- What Active Record's four dirty predicates return before and after save
for a modified attribute. -/
def dirtyPredicate (saved : Bool) (kind : String) : Bool :=
  match saved, kind with
  | false, "changed" => true
  | false, "will_save_change_to" => true
  | true, "previously_changed" => true
  | true, "saved_change_to" => true
  | _, _ => false

theorem dirty_shifts_on_save :
    dirtyPredicate false "changed" = true ∧ dirtyPredicate true "changed" = false ∧
    dirtyPredicate true "saved_change_to" = true :=
  ⟨rfl, rfl, rfl⟩

/-- The instance method type that the signatures give a predicate name. -/
def methodOf (written : List (String × String)) (name : String) : Option String :=
  (written.find? (fun entry => entry.1 == name)).map (·.2)

/-- Whether every query predicate is written as `() -> bool` and every
dirty predicate is written as `(?from: untyped, ?to: untyped) -> bool`, as
it reads: the checker `declared` is equal to it (`declared_eq_plain`). -/
def declaredPlain (written : List (String × String)) (predicates dirty : List String) : Bool :=
  predicates.all (fun name => methodOf written name == some "() -> bool") &&
    dirty.all (fun name => methodOf written name == some "(?from: untyped, ?to: untyped) -> bool")

/-! The kernel compares two strings byte by byte through their UTF-8
encoding, at about 0.3 ms a comparison, and a model of 60 columns takes
about 45 000 comparisons. Two numbers compare at once. So the checker
compares the number of each name (`key`), one to one with the name
(`key_inj`), and decides the same as `declaredPlain`. -/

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

/-- `methodOf` over the numbers of the names. -/
def methodOfKey (written : List (Nat × String)) (name : Nat) : Option String :=
  (written.find? (fun entry => entry.1 == name)).map (·.2)

theorem methodOfKey_map (written : List (String × String)) (name : String) :
    methodOfKey (written.map fun entry => (key entry.1, entry.2)) (key name) =
      methodOf written name := by
  simp only [methodOfKey, methodOf, List.find?_map, Option.map_map]
  congr 1
  · congr 1; funext entry; simp [Function.comp, key_beq]

/-- The checker of the certificate: `declaredPlain`, with the names
compared by their numbers. -/
def declared (written : List (String × String)) (predicates dirty : List String) : Bool :=
  let keyed := written.map fun entry => (key entry.1, entry.2)
  predicates.all (fun name => methodOfKey keyed (key name) == some "() -> bool") &&
    dirty.all (fun name => methodOfKey keyed (key name) == some "(?from: untyped, ?to: untyped) -> bool")

theorem declared_eq_plain (written : List (String × String)) (predicates dirty : List String) :
    declared written predicates dirty = declaredPlain written predicates dirty := by
  simp only [declared, declaredPlain, methodOfKey_map]

/-- Every query predicate in an accepted declaration returns `bool`. -/
theorem declared_predicates_return_bool (written : List (String × String))
    (predicates dirty : List String) (checked : declared written predicates dirty = true)
    (name : String) (member : name ∈ predicates) :
    methodOf written name = some "() -> bool" := by
  simp [declared_eq_plain, declaredPlain] at checked
  exact checked.1 name member

/-- A predicate left out of the signatures does not pass. -/
theorem a_missing_predicate_is_refused (written : List (String × String))
    (predicates dirty : List String) (name : String) (member : name ∈ predicates)
    (missing : methodOf written name = none) :
    declared written predicates dirty = false := by
  cases h : declared written predicates dirty
  · rfl
  · simp [declared_eq_plain, declaredPlain] at h
    have found := h.1 name member
    simp [missing] at found

end Sigfactory.ColumnPredicates

open Sigfactory.ColumnPredicates in
def main : IO Unit := do
  for (label, value) in [
    ("query_absent", ColumnValue.absent),
    ("query_zero", ColumnValue.zero),
    ("query_nonzero", ColumnValue.nonzero),
    ("query_blank", ColumnValue.blankText),
    ("query_text", ColumnValue.text)
  ] do
    IO.println s!"{label} {queryPredicate value}"
  for (label, saved, kind) in [
    ("dirty_before_changed", false, "changed"),
    ("dirty_before_will_save", false, "will_save_change_to"),
    ("dirty_after_changed", true, "changed"),
    ("dirty_after_previously_changed", true, "previously_changed"),
    ("dirty_after_saved_change_to", true, "saved_change_to")
  ] do
    IO.println s!"{label} {dirtyPredicate saved kind}"

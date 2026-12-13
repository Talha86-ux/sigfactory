-- An ordered mapping after the database adapter has decoded each stored value.
-- The storage type provides exact equality after adapter decoding.
import Std

namespace Sigfactory.Enum

abbrev MappingOf (α : Type) := List (String × α)
abbrev Mapping := MappingOf String

def read {α : Type} [DecidableEq α] (value : α) : MappingOf α → Option String
  | [] => none
  | (label, code) :: rest => if code = value then some label else read value rest

def codeFor {α : Type} (name : String) : MappingOf α → Option α
  | [] => none
  | (label, code) :: rest => if label = name then some code else codeFor name rest

def queryValue (name : String) (mapping : Mapping) : String :=
  (codeFor name mapping).getD name

theorem unmapped_query_retains_storage_value (name : String) (mapping : Mapping)
    (unknown : codeFor name mapping = none) : queryValue name mapping = name := by
  simp [queryValue, unknown]

theorem missing {α : Type} [DecidableEq α] (value : α) (m : MappingOf α) :
    read value m = none ↔ ∀ label, (label, value) ∉ m := by
  induction m with
  | nil => simp [read]
  | cons pair rest ih =>
    obtain ⟨k, v⟩ := pair
    by_cases h : v = value
    · subst v
      simp [read]
      exact ⟨k, by simp⟩
    · simp [read, h, Ne.symm h, ih]

theorem covered {α : Type} [DecidableEq α] (m : MappingOf α) (labels : List String)
    (check : m.all (fun p => labels.contains p.1) = true) (value : α) :
    read value m = none ∨ ∃ k ∈ labels, read value m = some k := by
  induction m with
  | nil => simp [read]
  | cons pair rest ih =>
    obtain ⟨k, code⟩ := pair
    simp at check
    by_cases h : code = value
    · exact .inr ⟨k, check.1, by simp [read, h]⟩
    · simpa [read, h] using ih (by simpa using check.2)

def Unique {α : Type} (m : MappingOf α) : Prop :=
  ∀ a b v, (a, v) ∈ m → (b, v) ∈ m → a = b

theorem roundTrip {α : Type} [DecidableEq α] (m : MappingOf α) :
    (∀ a v, (a, v) ∈ m → read v m = some a) ↔ Unique m := by
  constructor
  · intro ok a b v ha hb
    exact Option.some.inj ((ok a v ha).symm.trans (ok b v hb))
  · induction m with
    | nil => simp
    | cons pair rest ih =>
      obtain ⟨k, c⟩ := pair
      intro unique a v mem
      simp only [read]
      split
      · next h =>
          subst c
          rw [unique k a v (by simp) mem]
      · next h =>
          apply ih (fun x y w hx hy => unique x y w (by simp [hx]) (by simp [hy]))
          simpa [Ne.symm h] using mem

theorem first_matching_code {α : Type} [DecidableEq α]
    (earlier rest : MappingOf α) (label : String) (code : α)
    (skipped : ∀ row ∈ earlier, row.2 ≠ code) :
    read code (earlier ++ (label, code) :: rest) = some label := by
  induction earlier with
  | nil => simp [read]
  | cons row earlier ih =>
    obtain ⟨name, stored⟩ := row
    have different := skipped (name, stored) (by simp)
    simp [read, different, ih (fun row present => skipped row (by simp [present]))]

def assignedLabel {α : Type} (label : String) (mapping : MappingOf α) : Option String :=
  (codeFor label mapping).map (fun _ => label)

theorem attached_label_retained {α : Type} (label : String) (mapping : MappingOf α)
    (code : α) (defined : codeFor label mapping = some code) : assignedLabel label mapping = some label := by
  simp [assignedLabel, defined]

theorem stored_reads_its_label {α : Type} [DecidableEq α] (m : MappingOf α)
    (label : String) (code : α) (mem : (label, code) ∈ m) (unique : Unique m) :
    read code m = some label :=
  (roundTrip m).2 unique label code mem

example : read "unknown" [("pending", "pending"), ("paid", "paid"), ("shipped", "shipped")] = none := by decide
example : read "same" [("a", "same"), ("b", "same")] ≠ some "b" := by decide

end Sigfactory.Enum

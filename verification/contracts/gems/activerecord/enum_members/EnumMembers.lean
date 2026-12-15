import Std

-- An enum's mapping after the database adapter has decoded each stored
-- value: an ordered list of labels and codes, whose storage type gives
-- exact equality. A stored value reads the first label that has its code,
-- or nil when no label has it.
namespace Sigfactory.EnumMembers

abbrev MappingOf (α : Type) := List (String × α)

def read {α : Type} [DecidableEq α] (value : α) : MappingOf α → Option String
  | [] => none
  | (label, code) :: rest => if code = value then some label else read value rest

def codeFor {α : Type} (name : String) : MappingOf α → Option α
  | [] => none
  | (label, code) :: rest => if label = name then some code else codeFor name rest

-- A query by a label takes its code; any other name stays as it is.
def queryValue (name : String) (mapping : MappingOf String) : String :=
  (codeFor name mapping).getD name

-- An assigned label stays on the record until it is read again from the
-- table, even when another label has the same code.
def assignedLabel {α : Type} (label : String) (mapping : MappingOf α) : Option String :=
  (codeFor label mapping).map (fun _ => label)

/-- Every stored value reads a label the reader declares, or nil, when
each label of the mapping is one the reader declares. -/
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

/-- Each pair of `first` is read back: its code reads its label in `m`. -/
def readsBack {α : Type} [DecidableEq α] (first m : MappingOf α) : Bool :=
  first.all (fun p => read p.2 m == some p.1)

theorem readsBack_reads {α : Type} [DecidableEq α] (first m : MappingOf α)
    (checked : readsBack first m = true) (label : String) (code : α) (mem : (label, code) ∈ first) :
    read code m = some label := by
  unfold readsBack at checked
  have := List.all_eq_true.mp checked (label, code) mem
  simpa using this

-- What a query by a label, a stored value, and an assigned label give.
theorem unmapped_query_retains_storage_value (name : String) (mapping : MappingOf String)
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

theorem attached_label_retained {α : Type} (label : String) (mapping : MappingOf α)
    (code : α) (defined : codeFor label mapping = some code) : assignedLabel label mapping = some label := by
  simp [assignedLabel, defined]

theorem stored_reads_its_label {α : Type} [DecidableEq α] (m : MappingOf α)
    (label : String) (code : α) (mem : (label, code) ∈ m) (unique : Unique m) :
    read code m = some label :=
  (roundTrip m).2 unique label code mem

-- What the conformance saw on its own tables.
example : queryValue "packed" [("ready", "r"), ("packed", "p")] = "p" := by decide
example : read "legacy" [("ready", "r"), ("packed", "p")] = none := by decide
example : read "r" [("ready", "r"), ("packed", "p")] = some "ready" := by decide
example : read (99 : Int) [("queued", 0), ("dispatched", 1)] = none := by decide
example : assignedLabel "final_stop" ([("first_stop", 20), ("final_stop", 20)] : MappingOf Int) = some "final_stop" := by decide
example : read (20 : Int) [("first_stop", 20), ("final_stop", 20)] = some "first_stop" := by decide

end Sigfactory.EnumMembers

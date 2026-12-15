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

-- What the conformance saw on its own tables.
example : queryValue "packed" [("ready", "r"), ("packed", "p")] = "p" := by decide
example : read "legacy" [("ready", "r"), ("packed", "p")] = none := by decide
example : read "r" [("ready", "r"), ("packed", "p")] = some "ready" := by decide
example : read (99 : Int) [("queued", 0), ("dispatched", 1)] = none := by decide
example : assignedLabel "final_stop" ([("first_stop", 20), ("final_stop", 20)] : MappingOf Int) = some "final_stop" := by decide
example : read (20 : Int) [("first_stop", 20), ("final_stop", 20)] = some "first_stop" := by decide

end Sigfactory.EnumMembers

/- What a belongs_to reader gives on a saved record, for every
   application, where its key is NOT NULL and has a foreign key to the
   target's table.

   The reader gives its loaded target, or loads one when the key is
   present (`find_target?`), finding the target by the key's value
   through the target's scope for associations, and takes the first row.
   On a saved record the key holds a value (NOT NULL), and the foreign
   key makes the target's table hold a row with that id. With no default
   scope on the target, the lookup finds that row.

   So on a saved record the reader gives the target, never nil
   (`saved_reader_finds_the_target`), which is the saved world's type
   without the nil. On a record from `new` the key can be nil, and the
   reader gives nil (`unsaved_key_gives_nil`); a default scope can hide
   the row (`a_default_scope_can_hide_it`), which is why the contract
   asks for none. Ruby decodes the notes of one run. -/
namespace Sigfactory.SavedBelongsToReaders

section
variable {K T : Type} [DecidableEq K]

/-- The reader: the loaded target, or the first row of the target's
    table with the key's id that the scope keeps, when the key is
    present. -/
def reader (loaded : Option (Option T)) (key : Option K) (rows : List (K × T)) (keeps : T → Bool) : Option T :=
  match loaded with
  | some target => target
  | none =>
    match key with
    | none => none
    | some id => ((rows.filter (fun row => row.1 = id && keeps row.2)).map Prod.snd).head?

theorem saved_reader_finds_the_target (key : K) (rows : List (K × T)) (target : T)
    (fk : (key, target) ∈ rows) : ∃ found, reader none (some key) rows (fun _ => true) = some found := by
  unfold reader
  simp only
  cases h : ((rows.filter (fun row => row.1 = key && true)).map Prod.snd).head? with
  | some found => exact ⟨found, rfl⟩
  | none =>
    exfalso
    have hmem : target ∈ (rows.filter (fun row => row.1 = key && true)).map Prod.snd :=
      List.mem_map.mpr ⟨(key, target), List.mem_filter.mpr ⟨fk, by simp⟩, rfl⟩
    rw [List.head?_eq_none_iff] at h
    rw [h] at hmem
    cases hmem

theorem unsaved_key_gives_nil (rows : List (K × T)) (keeps : T → Bool) : reader none (none : Option K) rows keeps = none := rfl

end

theorem a_default_scope_can_hide_it : reader none (some 1) [(1, 0)] (fun _ => false) = (none : Option Nat) := by decide

/-- What the run saw and wrote: the conformance saw the reader give the
    target under both guards, and each saved type is its written type
    without the nil. -/
def agrees (guards : List String) (saved : List (String × String)) : Bool :=
  guards.contains "not_null" && guards.contains "foreign_key" && !saved.isEmpty &&
    saved.all (fun (written, gives) => decide (written = gives ++ "?"))

theorem agrees_sound (guards : List String) (saved : List (String × String)) (h : agrees guards saved = true) :
    "not_null" ∈ guards ∧ "foreign_key" ∈ guards ∧ ∀ row ∈ saved, row.1 = row.2 ++ "?" := by
  simp only [agrees, Bool.and_eq_true, List.contains_iff_mem, List.all_eq_true, decide_eq_true_eq] at h
  exact ⟨h.1.1.1, h.1.1.2, h.2⟩

end Sigfactory.SavedBelongsToReaders

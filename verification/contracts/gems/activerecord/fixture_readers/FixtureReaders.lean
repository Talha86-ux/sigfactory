/- What the reader of a fixture set gives, for every application.

   `method_missing` answers a name that `fixtures :all` put in
   `fixture_sets` with `access_fixture`. That pops a last `:reload` or
   `true`, notes whether exactly one name is left, takes every fixture's
   name when none is, and maps each name to its fixture's record
   (`find_by!` on the set's model), raising for a name the set lacks; it
   gives the one record when one name was left, else the Array.

   So one name, with or without `:reload`, gives that record
   (`one_name_gives_its_record`); no name, or `:reload` alone, gives an
   Array of every fixture's record (`no_name_gives_every_record`); and
   two names or more give an Array of their records
   (`several_names_give_an_array`), each of the set's model, matching
   the overloads the contract writes. A name the set lacks raises
   (`a_missing_name_raises`). Ruby decodes the observations of one run. -/
namespace Sigfactory.FixtureReaders

/-- An argument of a reader: a fixture's name, or `:reload` (or `true`). -/
inductive Arg (N : Type) where
  | name (fixture : N)
  | reload

section
variable {N M : Type}

/-- What a reader gives: one record, or an Array of records. A call
    that raises gives none. -/
inductive Given (M : Type) where
  | one (record : M)
  | many (records : List M)

/-- The record of one argument: the fixture's record, or none (a raise)
    for a name the set lacks or a `:reload` that was not last. -/
def recordOf (find : N → Option M) : Arg N → Option M
  | .name fixture => find fixture
  | .reload => none

/-- `access_fixture`, with `keys` the set's fixture names and `find` the
    record of each. -/
def access (keys : List N) (find : N → Option M) (args : List (Arg N)) : Option (Given M) :=
  let names := match args.getLast? with
    | some .reload => args.dropLast
    | _ => args
  let single := names.length == 1
  let wanted := if names.isEmpty then keys.map .name else names
  match wanted.mapM (recordOf find) with
  | none => none
  | some records => if single then records.head?.map .one else some (.many records)

theorem one_name_gives_its_record (keys : List N) (find : N → Option M) (fixture : N) (record : M)
    (h : find fixture = some record) :
    access keys find [.name fixture] = some (.one record) ∧
      access keys find [.name fixture, .reload] = some (.one record) := by
  simp [access, recordOf, h]

theorem mapM_found (find : N → Option M) :
    ∀ keys : List N, (∀ k ∈ keys, (find k).isSome) →
      ∃ records : List M, (keys.map Arg.name).mapM (recordOf find) = some records ∧ records.length = keys.length
  | [], _ => ⟨[], rfl, rfl⟩
  | k :: rest, h => by
    obtain ⟨record, hk⟩ := Option.isSome_iff_exists.mp (h k (by simp))
    obtain ⟨records, hrest, hlen⟩ := mapM_found find rest (fun x hx => h x (by simp [hx]))
    exact ⟨record :: records, by simp [List.mapM_cons, recordOf, hk, hrest], by simp [hlen]⟩

/-- No name, or `:reload` alone, gives an Array of every fixture's
    record. -/
theorem no_name_gives_every_record (keys : List N) (find : N → Option M) (h : ∀ k ∈ keys, (find k).isSome) :
    (∃ records, access keys find [] = some (.many records) ∧ records.length = keys.length) ∧
      (∃ records, access keys find [.reload] = some (.many records) ∧ records.length = keys.length) := by
  obtain ⟨records, hm, hlen⟩ := mapM_found find keys h
  constructor <;> exact ⟨records, by simp [access, hm], hlen⟩

/-- Two names or more give an Array of their records. -/
theorem several_names_give_an_array (keys : List N) (find : N → Option M) (first second : N) (rest : List N)
    (h : ∀ k ∈ first :: second :: rest, (find k).isSome) :
    ∃ records, access keys find ((first :: second :: rest).map .name) = some (.many records) ∧
      records.length = rest.length + 2 := by
  obtain ⟨records, hm, hlen⟩ := mapM_found find (first :: second :: rest) h
  refine ⟨records, ?_, by simpa using hlen⟩
  have hlast : ((first :: second :: rest).map Arg.name).getLast? ≠ some (Arg.reload : Arg N) := by
    rw [List.getLast?_map]
    cases (first :: second :: rest).getLast? <;> simp
  unfold access
  split
  · next heq => exact absurd heq hlast
  · simp at hm
    simp [hm]

/-- A name the set lacks raises. -/
theorem a_missing_name_raises (keys : List N) (find : N → Option M) (fixture : N) (h : find fixture = none) :
    access keys find [.name fixture] = none := by
  simp [access, recordOf, h]

end

/-- The conformance's set: two fixtures of SigfactoryCrate. -/
def crates : List Nat := [0, 1]

def crate (fixture : Nat) : Option String := if fixture < 2 then some "SigfactoryCrate" else none

/-- What a reader gave, as the conformance writes it: the record's class,
    or `Array:` and how many records. -/
def shown : Option (Given String) → String
  | some (.one record) => record
  | some (.many records) => "Array:" ++ toString records.length
  | none => "raised"

/-- The calls of the conformance, in the order of the contract's SEEN:
    one name, one name and `:reload`, two names, none, and `:reload`
    alone. -/
def calls : List (List (Arg Nat)) := [[.name 0], [.name 0, .reload], [.name 0, .name 1], [], [.reload]]

/-- What the conformance saw: each call gave what the model gives. -/
def agrees (answers : List String) : Bool := decide (answers = calls.map (fun args => shown (access crates crate args)))

theorem agrees_sound (answers : List String) (h : agrees answers = true) :
    answers = calls.map (fun args => shown (access crates crate args)) := of_decide_eq_true h

end Sigfactory.FixtureReaders

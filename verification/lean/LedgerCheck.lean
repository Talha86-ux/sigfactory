import Hypotheses
import Std.Data.HashMap

/-!
A checked withdrawal of a layered ledger.

A script (or this file's `main`) proposes which rows a list of refuted
hypotheses withdraws. Lean does not trust the proposal: `certified` proves
that when every row passes the local check `rowOk`, the proposal is exactly
the set `withdrawExact` describes, the rows whose context holds a refuted
hypothesis. The check is one pass over the rows, each looking only at its
own hypotheses and its deps.
-/

namespace LedgerCheck
open Hypotheses

variable {Hyp : Type} {holds : Hyp → Prop}

/-- A row's withdrawal is consistent with its own hypotheses and its deps. -/
def rowOk [DecidableEq Hyp] (g : Graph Hyp holds) (refuted : List Hyp) (inW : Nat → Bool) (i : Nat) : Bool :=
  inW i == ((g.assumes i).any (refuted.contains ·) || (g.deps i).any inW)

/-- One step of the context: a row is on a refuted hypothesis when its own
hypotheses hold one or a dep is. -/
theorem badStep (g : Graph Hyp holds) (refuted : List Hyp) (i : Nat) :
    (∃ h ∈ refuted, InGamma g i h) ↔
      (∃ h ∈ g.assumes i, h ∈ refuted) ∨ ∃ j ∈ g.deps i, ∃ h ∈ refuted, InGamma g j h := by
  constructor
  · rintro ⟨h, bad, inj⟩
    cases inj with
    | own own => exact .inl ⟨h, own, bad⟩
    | lemma mem inj => exact .inr ⟨_, mem, h, bad, inj⟩
  · rintro (⟨h, own, bad⟩ | ⟨j, mem, h, bad, inj⟩)
    · exact ⟨h, bad, .own own⟩
    · exact ⟨h, bad, .lemma mem inj⟩

theorem certified [DecidableEq Hyp] (g : Graph Hyp holds) (refuted : List Hyp) (inW : Nat → Bool)
    (ok : ∀ i, rowOk g refuted inW i = true) (i : Nat) :
    inW i = true ↔ ∃ h ∈ refuted, InGamma g i h := by
  suffices key : ∀ n i, g.layer i < n → (inW i = true ↔ ∃ h ∈ refuted, InGamma g i h) from
    key _ i (Nat.lt_succ_self _)
  intro n
  induction n with
  | zero => intro i lt; exact absurd lt (Nat.not_lt_zero _)
  | succ n ih =>
    intro i lt
    have row := ok i
    simp only [rowOk, beq_iff_eq] at row
    rw [row, badStep]
    simp only [Bool.or_eq_true, List.any_eq_true, List.contains_iff_mem]
    constructor
    · rintro (⟨h, own, bad⟩ | ⟨j, mem, w⟩)
      · exact .inl ⟨h, own, bad⟩
      · have low := Nat.lt_of_lt_of_le (g.lower i j mem) (Nat.le_of_lt_succ lt)
        exact .inr ⟨j, mem, (ih j low).mp w⟩
    · rintro (⟨h, own, bad⟩ | ⟨j, mem, b⟩)
      · exact .inl ⟨h, own, bad⟩
      · have low := Nat.lt_of_lt_of_le (g.lower i j mem) (Nat.le_of_lt_succ lt)
        exact .inr ⟨j, mem, (ih j low).mpr b⟩

/-- The checked set agrees with the computed one of Hypotheses. -/
theorem agrees [DecidableEq Hyp] (g : Graph Hyp holds) (refuted : List Hyp) (inW : Nat → Bool)
    (ok : ∀ i, rowOk g refuted inW i = true) (i : Nat) :
    inW i = withdrawn g refuted i := by
  cases w : withdrawn g refuted i with
  | true => exact (certified g refuted inW ok i).mpr ((withdrawExact g refuted i).mp w)
  | false =>
    cases c : inW i with
    | false => rfl
    | true =>
      have := (withdrawExact g refuted i).mpr ((certified g refuted inW ok i).mp c)
      rw [w] at this
      cases this

end LedgerCheck

#print axioms LedgerCheck.certified
#print axioms LedgerCheck.agrees

/-! The executable side: read the ledger, build the graph with its layer
check as the proof of `lower`, propose the withdrawal in layer order, and
check every row. -/

namespace LedgerCheck

structure Row where
  layer : Nat
  assumes : List String
  deps : List Nat

def depsOf (rows : Array Row) (i : Nat) : List Nat :=
  if h : i < rows.size then rows[i].deps else []

def layerOf (rows : Array Row) (i : Nat) : Nat :=
  if h : i < rows.size then rows[i].layer else 0

def assumesOf (rows : Array Row) (i : Nat) : List String :=
  if h : i < rows.size then rows[i].assumes else []

def allLower (rows : Array Row) : Bool :=
  (List.range rows.size).all fun i => (depsOf rows i).all fun j => decide (layerOf rows j < layerOf rows i)

theorem lowerOf (rows : Array Row) (ok : allLower rows = true) :
    ∀ i, ∀ j ∈ depsOf rows i, layerOf rows j < layerOf rows i := by
  intro i j mem
  by_cases h : i < rows.size
  · simp only [allLower, List.all_eq_true, List.mem_range, decide_eq_true_eq] at ok
    exact ok i h j mem
  · simp [depsOf, h] at mem

def graphOf (rows : Array Row) (ok : allLower rows = true) : Hypotheses.Graph String (fun _ => True) where
  Sound := fun _ => True
  assumes := assumesOf rows
  deps := depsOf rows
  layer := layerOf rows
  lower := lowerOf rows ok
  rule := fun _ _ _ => trivial

/-- The proposal: rows in increasing layer, each withdrawn when its own
hypotheses or a dep already marked hold a refuted one. Untrusted. -/
def propose (rows : Array Row) (refuted : List String) : Array Bool := Id.run do
  let order := (List.range rows.size).toArray.qsort (fun a b => layerOf rows a < layerOf rows b)
  let mut w := Array.replicate rows.size false
  for i in order do
    let own := (assumesOf rows i).any (refuted.contains ·)
    let viaDep := (depsOf rows i).any fun j => w[j]!
    w := w.set! i (own || viaDep)
  return w

end LedgerCheck

open LedgerCheck in
def main (args : List String) : IO UInt32 := do
  let path :: refuted := args | IO.eprintln "usage: LedgerCheck LEDGER.tsv [REFUTED_ID ...]"; return 2
  let lines := (← IO.FS.readFile path).splitOn "\n" |>.filter (· ≠ "")
  let head := (lines.headD "").splitOn "\t"
  let col := fun (name : String) => head.idxOf name
  let body := lines.drop 1 |>.map (·.splitOn "\t")
  let split := fun (s : String) => (s.splitOn ",").filter (· ≠ "")
  let ids : Std.HashMap String Nat := body.foldl (init := {}) fun m f => m.insert (f.getD (col "row_id") "") m.size
  let mut missing := 0
  let mut rows : Array Row := #[]
  for f in body do
    let deps := (split (f.getD (col "deps") "")).filterMap fun d => ids.get? d
    missing := missing + (split (f.getD (col "deps") "")).length - deps.length
    rows := rows.push ⟨(f.getD (col "layer") "0").toNat!, split (f.getD (col "assumes") ""), deps⟩
  if missing > 0 then
    IO.println s!"missing_dep\t{missing}"; return 1
  if ok : allLower rows = true then
    let g := graphOf rows ok
    let w := propose rows refuted
    let inW := fun i => w.getD i false
    let checked := (List.range rows.size).all fun i => rowOk g refuted inW i
    IO.println s!"rows\t{rows.size}\nwithdrawn\t{(w.toList.filter id).length}\ncertified\t{checked}"
    return if checked then 0 else 1
  else
    IO.println "not_lower\ttrue"; return 1

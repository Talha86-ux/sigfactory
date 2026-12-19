import LedgerCheck
import Std.Data.HashMap

/-!
Reads a layered ledger as TSV and checks its withdrawal with LedgerCheck.
The reading knows the ledger's columns, which are sigfactory's; the
theorems it relies on know no ledger format and live in LedgerCheck.lean, so
they can move to a shared library without this file.
-/

open LedgerCheck in
def main (args : List String) : IO UInt32 := do
  let path :: refuted := args | IO.eprintln "usage: LedgerMain LEDGER.tsv [REFUTED_ID ...]"; return 2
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

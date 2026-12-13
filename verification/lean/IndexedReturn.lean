import LocalReturn

namespace Sigfactory.IndexedReturn

open Sigfactory.LiteralMethod

inductive Origin where
  | argument (slot : Nat)
  | indexed (slot : Nat) (index : Int)
  | literal (kind : Kind)
  | tuple (positions : List (Nat × Int))
  deriving DecidableEq

inductive Atom where
  | local (name : String)
  | atIndex (name : String) (index : Int)
  | literal (kind : Kind)

inductive Term where
  | atom (expression : Atom)
  | tuple (items : List Atom)

abbrev State := List (String × Origin)

def findLocal (state : State) (name : String) : Option Origin :=
  (state.find? (fun row => row.1 == name)).map Prod.snd

-- The second component tracks the array-only requirement even when
-- the value of a lookup is discarded by a subsequent assignment.
def atom (state : State) : Atom → Option (Origin × List Nat)
  | .local name => (findLocal state name).map (fun origin => (origin, []))
  | .literal kind => some (.literal kind, [])
  | .atIndex name index =>
      match findLocal state name with
      | some (.argument slot) => some (.indexed slot index, [slot])
      | _ => none

def term (state : State) : Term → Option (Origin × List Nat)
  | .atom expression => atom state expression
  | .tuple items => do
      let rows ← items.mapM (fun expression => do
        let (result, required) ← atom state expression
        match result with
        | .indexed slot index => some ((slot, index), required)
        | _ => none)
      return (.tuple (rows.map Prod.fst), rows.flatMap Prod.snd)

def execute (state : State) (output : Term) : List (String × Term) → Option (Origin × List Nat)
  | [] => term state output
  | (target, expression) :: rest => do
      let (origin, used) ← term state expression
      let (result, subsequent) ← execute ((target, origin) :: state) output rest
      return (result, used ++ subsequent)

def verifies (names : List String) (writes : List (String × Term)) (output : Term) (slot : Nat) (index : Int) : Bool :=
  let state := names.zipIdx.map (fun (name, n) => (name, Origin.argument n))
  match execute state output writes with
  | some (.indexed source offset, slots) =>
      source == slot && offset == index && slots.all (fun selected => selected == slot)
  | _ => false

def verifiesTuple (names : List String) (writes : List (String × Term)) (output : Term)
    (slot : Nat) (indices : List Int) (width : Nat) : Bool :=
  let state := names.zipIdx.map (fun (name, n) => (name, Origin.argument n))
  match execute state output writes with
  | some (.tuple positions, slots) =>
      indices.length == width && positions == indices.map (fun index => (slot, index)) &&
        slots.all (fun selected => selected == slot)
  | _ => false

def read {Element : Type} (items : List Element) (index : Int) : Option Element :=
  let position := if index < 0 then (items.length : Int) + index else index
  if position < 0 then none else items[position.toNat]?

theorem empty_is_absent {Element : Type} (index : Int) :
    read ([] : List Element) index = none := by
  simp [read]

theorem zero_reads_head {Element : Type} (head : Element) (tail : List Element) :
    read (head :: tail) 0 = some head := by simp [read]

theorem changing_array_slot_rejected :
    verifies ["first", "second"] [("temp", .atom (.local "second"))] (.atom (.atIndex "temp" 0)) 0 0 = false := rfl

def readTuple {Element : Type} (items : List Element) (indices : List Int) : List (Option Element) :=
  indices.map (read items)

theorem tuple_preserves_length {Element : Type} (items : List Element) (indices : List Int) :
    (readTuple items indices).length = indices.length := by simp [readTuple]

theorem empty_input_has_nil_slots :
    readTuple ([] : List Nat) [0, 2] = [none, none] := rfl

theorem swapped_indices_change_tuple :
    readTuple [1, 2, 3] [0, 2] ≠ readTuple [1, 2, 3] [2, 0] := by decide

end Sigfactory.IndexedReturn

-- What a constant bound to a literal or a frozen container holds after the
-- application runs: a step that does not rebind it keeps the kind of each
-- element, and a frozen array takes no new element.
import Std

namespace Sigfactory.Constants

inductive Atom where
  | int (value : Int)
  | text (value : String)
  deriving DecidableEq

inductive Kind where
  | integer | string
  deriving DecidableEq

def kind : Atom → Kind
  | .int _ => .integer
  | .text _ => .string

structure Binding where
  values : List Atom
  frozen : Bool
  deriving DecidableEq

inductive Step where
  | appendInt (value : Int)
  | editStrings (suffix : String)
  | rebind (next : Binding)
  deriving DecidableEq

def edit (suffix : String) : Atom → Atom
  | .text s => .text (s ++ suffix)
  | v => v

def run (binding : Binding) : Step → Binding
  | .appendInt n =>
      if binding.frozen then binding else { binding with values := binding.values ++ [.int n] }
  | .editStrings suffix => { binding with values := binding.values.map (edit suffix) }
  | .rebind next => next

theorem edit_keeps_kind (suffix : String) (atom : Atom) : kind (edit suffix atom) = kind atom := by
  cases atom <;> rfl

theorem frozen_keeps_element_kinds (binding : Binding) (step : Step)
    (frozen : binding.frozen = true)
    (noRebind : ∀ next, step ≠ .rebind next) :
    (run binding step).values.map kind = binding.values.map kind := by
  cases step with
  | appendInt n => simp [run, frozen]
  | editStrings suffix => simp [run, List.map_map, Function.comp_def, edit_keeps_kind]
  | rebind next => exact (noRebind next rfl).elim

theorem rebind_changes_kind :
    (run ⟨[.text "a"], true⟩ (.rebind ⟨[.int 3], true⟩)).values.map kind = [.integer] := rfl

def label (binding : Binding) : String :=
  String.intercalate "," (binding.values.map fun a => match kind a with
    | .integer => "integer"
    | .string => "string")

end Sigfactory.Constants

open Sigfactory.Constants

def main : IO Unit := do
  for frozen in [false, true] do
    let initial : Binding := ⟨[.text "a"], frozen⟩
    for (operation, step) in [("append", Step.appendInt 3), ("edit", .editStrings "b"), ("rebind", .rebind ⟨[.int 3], true⟩)] do
      IO.println s!"{frozen} {operation} {label (run initial step)}"

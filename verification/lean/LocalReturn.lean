import DependencyTuple

namespace Sigfactory.LocalReturn

open Sigfactory.DependencyTuple
open Sigfactory.LiteralMethod

inductive Expression where
  | local (name : String)
  | literal (kind : Kind)

abbrev Bindings := List (String × Item)

def binding (state : Bindings) : Expression → Option Item
  | .local name => (state.find? (fun entry => entry.1 == name)).map Prod.snd
  | .literal kind => some (.constant kind)

def execute (state : Bindings) (output : Expression) : List (String × Expression) → Option Item
  | [] => binding state output
  | (target, source) :: rest =>
      (binding state source).bind (fun value => execute ((target, value) :: state) output rest)

def fits : Item → Item → Bool
  | .slot first, .slot second => first == second
  | .constant source, .constant declared => compatible source declared
  | _, _ => false

def check (names : List String) (writes : List (String × Expression)) (output : Expression) (declared : Item) : Bool :=
  let initial := names.zipIdx.map (fun (name, index) => (name, Item.slot index))
  match execute initial output writes with
  | some item => fits item declared
  | none => false

theorem alias_copies_original_slot :
    check ["input", "other"] [("result", .local "input"), ("input", .local "other")] (.local "result") (.slot 0) = true :=
  rfl

theorem reassignment_changes_output :
    check ["input", "other"] [("result", .local "input"), ("result", .local "other")] (.local "result") (.slot 0) = false :=
  rfl

end Sigfactory.LocalReturn

import Std

-- The model of the association macros a model's class body calls:
-- `has_many`, `has_one`, `belongs_to`, and `has_and_belongs_to_many`.
-- A declaration that the association contract types is written with its
-- name, the model whose query its scope lambda runs on and gives, its
-- options, and the module its block extends. Every other declaration of
-- the same kind keeps the library's untyped call, which may still read
-- its target's query in the scope lambda. The checker holds the written
-- overloads of one kind to the typed declarations of that kind.
namespace Sigfactory.AssociationMacros

/-- One typed declaration: its name, the model whose query the scope
lambda runs on and gives (none for no scope), its options as keyword
and type, and the module its block extends (none for no block). -/
structure Declared where
  name : String
  scope : Option String
  options : List (String × String)
  block : Option String
  deriving DecidableEq

/-- One written overload of a macro. -/
inductive Written where
  | typed (declared : Declared)
  /-- The library's untyped call for a declaration with this name. -/
  | loose (name : String)
  /-- The untyped call whose scope lambda reads the named model's query. -/
  | scoped (name : String) (target : String)
  | other
  deriving DecidableEq

/-- The name an untyped overload keeps. -/
def untypedName : Written → Option String
  | .loose name => some name
  | .scoped name _ => some name
  | _ => none

/-- Each overload is one the rule writes: a typed declaration that the
contract found, or an untyped call for a name it did not type. -/
def overloadAllowed (expected : List Declared) : Written → Bool
  | .typed declared => expected.contains declared
  | .loose name => !expected.any (fun d => d.name == name)
  | .scoped name _ => !expected.any (fun d => d.name == name)
  | .other => false

/-- Every typed declaration of the kind is written, and every written
overload is one the rule writes, so no untyped overload hides a typed
one. -/
def macrosWritten (written : List Written) (expected : List Declared) : Bool :=
  expected.all (fun d => written.contains (.typed d)) && written.all (overloadAllowed expected)

theorem a_missing_declaration_is_refused (written : List Written) (declared : Declared) (rest : List Declared)
    (missing : written.contains (.typed declared) = false) :
    macrosWritten written (declared :: rest) = false := by
  simp only [macrosWritten, List.all_cons, missing, Bool.false_and]

theorem an_untyped_overload_cannot_hide_a_typed_one (written : List Written) (declared : Declared)
    (rest : List Declared) (ok : macrosWritten written (declared :: rest) = true) :
    written.contains (.loose declared.name) = false := by
  cases h : written.contains (.loose declared.name)
  · rfl
  · simp [macrosWritten] at ok
    have := ok.2 (.loose declared.name) (by simpa using h)
    simp [overloadAllowed] at this

theorem an_unknown_overload_is_refused (expected : List Declared) :
    overloadAllowed expected .other = false := rfl

end Sigfactory.AssociationMacros

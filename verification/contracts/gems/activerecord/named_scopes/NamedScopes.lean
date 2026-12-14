import Std

/-
The relation a named scope gives: the scope body's relation, or the
original one when the body gives nil, with the scope's extension module
attached when the scope has a block.

The relation and its extensions are the ones of the association extension
model (lean/AssociationExtension.lean). A folder model imports only Std
and the models of other contracts, and that model is not a contract yet,
so the three definitions and the one lemma this file needs are written
here again. They must stay the same as there.
-/

namespace Sigfactory.NamedScopes

structure Relation where
  model : String
  extensions : List String
  deriving DecidableEq

def attach (relation : Relation) (moduleName : String) : Relation :=
  { relation with extensions := moduleName :: relation.extensions }

def ordinaryQuery (relation : Relation) : Relation := relation

theorem ordinary_query_preserves_attachment (relation : Relation) (moduleName : String) :
    moduleName ∈ (ordinaryQuery (attach relation moduleName)).extensions := by
  simp [ordinaryQuery, attach]

def execute (original : Relation) (body : Option Relation) (extension : Option String) : Relation :=
  let selected := body.getD original
  match extension with
  | none => selected
  | some name => attach selected name

theorem nil_body_keeps_original_model (original : Relation) (extension : Option String) :
    (execute original none extension).model = original.model := by
  cases extension <;> rfl

theorem scope_preserves_body_model (original body : Relation) (extension : Option String) :
    (execute original (some body) extension).model = body.model := by
  cases extension <;> rfl

theorem query_keeps_scope_method (original body : Relation) (extension : String) :
    extension ∈ (ordinaryQuery (execute original (some body) (some extension))).extensions := by
  exact ordinary_query_preserves_attachment body extension

end Sigfactory.NamedScopes

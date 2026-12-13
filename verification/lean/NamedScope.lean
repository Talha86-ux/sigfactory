import AssociationExtension

namespace Sigfactory.NamedScope

open Sigfactory.AssociationExtension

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

end Sigfactory.NamedScope

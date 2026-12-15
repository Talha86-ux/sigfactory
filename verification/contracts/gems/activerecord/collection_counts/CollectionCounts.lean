namespace Sigfactory.CollectionCounts

/-! A grouped count can give a map. One interface is shared by all
direct readers of a model, so each reader must be ungrouped. -/

def accepts (defaultScope : Bool) (scopes : List Bool) (written : List String) : Bool :=
  !defaultScope && !scopes.isEmpty && scopes.all (· == false) &&
    written == ["() -> ::Integer", "(::String) -> ::Integer"]

theorem no_grouped_reader {d scopes written} (ok : accepts d scopes written = true) :
    d = false ∧ true ∉ scopes := by
  simp [accepts] at ok
  exact ⟨ok.1.1.1, ok.1.2⟩

end Sigfactory.CollectionCounts

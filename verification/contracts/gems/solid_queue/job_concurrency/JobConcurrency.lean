namespace Sigfactory.JobConcurrency

/-! The hook adds one class method. Only its keyword list matters here.
The values stored on the job and the return value have no claimed type. -/

def optionalKeys := ["to", "group", "duration", "on_conflict"]

def accepts (installed settings : Bool) (required optional written : List String) : Bool :=
  installed && settings && required == ["key"] && optional == optionalKeys &&
  written == ["(key: untyped, ?to: untyped, ?group: untyped, ?duration: untyped, ?on_conflict: untyped) -> untyped"]

theorem requires_key {installed settings required optional written}
    (ok : accepts installed settings required optional written = true) :
    installed = true ∧ required = ["key"] ∧ optional = optionalKeys := by
  simp [accepts] at ok
  exact ⟨ok.1.1.1.1, ok.1.1.2, ok.1.2⟩

end Sigfactory.JobConcurrency

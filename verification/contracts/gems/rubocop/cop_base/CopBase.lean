/- Only the observed call may be offered to the skeleton reader.
   Ruby decodes the method type and the list of verified bases. -/
namespace Sigfactory.CopBase

def inheritedCall (observed written offered : Bool) : Bool :=
  observed && written && offered

theorem checked (a b c : Bool) (h : inheritedCall a b c = true) :
    a = true ∧ b = true ∧ c = true := by
  simp [inheritedCall] at h
  exact ⟨h.1.1, h.1.2, h.2⟩

end Sigfactory.CopBase

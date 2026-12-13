-- Which keyword names an overload may pass, and which a method takes.
-- `rest` is `**kwargs`. `other` stands for every name neither side wrote
-- down. Values of the keywords are out of this comparison.
import Std

namespace Sigfactory.KeywordNames

structure Side where
  reqSize : Bool
  reqColor : Bool
  reqOther : Bool
  optSize : Bool
  optColor : Bool
  optOther : Bool
  rest : Bool

/-- Every required name is present, and every present name was written
    down unless this side has a keyword rest. -/
def allows (s : Side) (size color other : Bool) : Bool :=
  (!s.reqSize || size) && (!s.reqColor || color) && (!s.reqOther || other) &&
    (s.rest ||
      (!size || s.reqSize || s.optSize) &&
      (!color || s.reqColor || s.optColor) &&
      (!other || s.reqOther || s.optOther))

def clash (method sig : Side) (size color other : Bool) : Bool :=
  allows sig size color other && !allows method size color other

/-- Some combination of names the signature allows and the method does not. -/
def bad (method sig : Side) : Bool :=
  clash method sig false false false || clash method sig true false false ||
    clash method sig false true false || clash method sig false false true ||
    clash method sig true true false || clash method sig true false true ||
    clash method sig false true true || clash method sig true true true

theorem clash_silent (method sig : Side) (size color other : Bool)
    (h : clash method sig size color other = false) :
    allows sig size color other = true → allows method size color other = true := by
  intro hs
  unfold clash at h
  simp at h
  exact h hs

theorem silent_clash (method sig : Side) (size color other : Bool)
    (h : allows sig size color other = true → allows method size color other = true) :
    clash method sig size color other = false := by
  unfold clash
  cases hs : allows sig size color other
  · simp
  · have hm := h hs
    simp [hm]

/-- The comparison is empty exactly when every keyword set the signature
    allows is one the method takes. -/
theorem correct (method sig : Side) :
    bad method sig = false ↔
      ∀ size color other,
        allows sig size color other = true → allows method size color other = true := by
  constructor
  · intro h size color other
    unfold bad at h
    simp [Bool.or_eq_false_iff] at h
    cases size <;> cases color <;> cases other
    · exact clash_silent method sig false false false h.1.1.1.1.1.1.1
    · exact clash_silent method sig false false true h.1.1.1.1.2
    · exact clash_silent method sig false true false h.1.1.1.1.1.2
    · exact clash_silent method sig false true true h.1.2
    · exact clash_silent method sig true false false h.1.1.1.1.1.1.2
    · exact clash_silent method sig true false true h.1.1.2
    · exact clash_silent method sig true true false h.1.1.1.2
    · exact clash_silent method sig true true true h.2
  · intro h
    unfold bad
    simp [silent_clash method sig false false false (h false false false),
      silent_clash method sig true false false (h true false false),
      silent_clash method sig false true false (h false true false),
      silent_clash method sig false false true (h false false true),
      silent_clash method sig true true false (h true true false),
      silent_clash method sig true false true (h true false true),
      silent_clash method sig false true true (h false true true),
      silent_clash method sig true true true (h true true true)]

end Sigfactory.KeywordNames

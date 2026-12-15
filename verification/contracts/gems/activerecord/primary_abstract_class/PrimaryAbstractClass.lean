-- The registration of an application's abstract root class: the first
-- class that says primary_abstract_class is kept, the same class may say
-- it again, and another class is refused while the first stays.
namespace Sigfactory.PrimaryAbstractClass

def registerPrimary (current : Option String) (candidate : String) : Except String String :=
  match current with
  | none => .ok candidate
  | some existing => if existing = candidate then .ok candidate else .error existing

theorem primary_registration_returns_receiver (current : Option String) (candidate result : String)
    (successful : registerPrimary current candidate = .ok result) : result = candidate := by
  cases current with
  | none => simpa [registerPrimary, eq_comm] using successful
  | some existing =>
    by_cases same : existing = candidate
    · simpa [registerPrimary, same, eq_comm] using successful
    · simp [registerPrimary, same] at successful

-- This restates the definition of registerPrimary; primary_abstract_class.rb invokes it by name.
theorem primary_registration_preserves_conflict (existing candidate : String) (different : existing ≠ candidate) :
    registerPrimary (some existing) candidate = .error existing := by
  simp [registerPrimary, different]

end Sigfactory.PrimaryAbstractClass

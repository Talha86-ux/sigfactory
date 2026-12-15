import Std

namespace Sigfactory.DeviseControllers

/-! Devise's controllers, for every application.

DeviseController's class line names `Devise.parent_controller.constantize`,
the controller that the application sets, and the callbacks controller's
class line names DeviseController. So a class that inherits either one
reaches the application's controller, and from there whatever that one
inherits. -/

/-- The classes the contract writes, and the ones their superclasses can
name: `parent` is the controller the application sets, whatever its
name. -/
inductive Klass where
  | deviseController | omniauthCallbacks | parent | other
  deriving DecidableEq

/-- The superclass each class of Devise names in its locked source. -/
def superOf : Klass → Option Klass
  | .deviseController => some .parent
  | .omniauthCallbacks => some .deviseController
  | _ => none

/-- The callbacks controller reaches the application's controller in two
steps. -/
theorem callbacks_reach_parent : (superOf .omniauthCallbacks).bind superOf = some .parent := rfl

/-- The checker of one run: the written signatures give each of the two
classes, and each one the superclass its source names. -/
def accepts (written : List (Klass × Klass)) : Bool :=
  written.all (fun pair => superOf pair.1 == some pair.2) &&
    written.any (·.1 == .deviseController) && written.any (·.1 == .omniauthCallbacks)

/-- A written superclass that the checker accepts is the one the source
names. -/
theorem accepted_is_the_source (written : List (Klass × Klass)) (h : accepts written = true)
    (pair : Klass × Klass) (hp : pair ∈ written) : superOf pair.1 = some pair.2 := by
  simp only [accepts, Bool.and_eq_true, List.all_eq_true, beq_iff_eq] at h
  exact h.1.1 pair hp

/-- A DeviseController written with another superclass than the parent is
refused, whatever else is written. -/
theorem other_parent_refused (rest : List (Klass × Klass)) :
    accepts ((.deviseController, .other) :: rest) = false := by
  simp [accepts, superOf]

end Sigfactory.DeviseControllers

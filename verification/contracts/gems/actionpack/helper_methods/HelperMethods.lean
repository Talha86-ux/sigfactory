/- A controller's helper method, for every application.

   helper_method writes into the controller's HelperMethods module a def
   of each name that calls `controller.send(name, ...)` with every
   argument and the block. send looks the name up from the controller's
   class through its ancestors, private methods included, so a subclass's
   override answers ahead of the method it overrides.

   So a view of the controller that calls the helper gets exactly what
   the controller's own method of the name gives for the same arguments
   (`helper_gives_what_the_controller_gives`), whichever class of the
   chain defines it. That is the forwarding the contract records. It
   holds while the module's def is the one helper_method wrote and the
   view's controller is the controller whose module it is:
   `a_def_written_again_breaks_it` and `another_controller_breaks_it`
   show that the contract's two assumptions cannot be dropped. Ruby
   decodes the observations of one run. -/
namespace Sigfactory.HelperMethods

section
variable {N A R : Type} [DecidableEq N]

/-- The methods one class or module defines, by name, private ones
    included. A call takes its arguments and its block as one `A`. -/
abbrev Table (N A R : Type) := List (N × (A → R))

/-- The method a name finds from a class through its ancestors, nearest
    first: what send calls. -/
def lookup : List (Table N A R) → N → Option (A → R)
  | [], _ => none
  | table :: rest, name =>
    match table.lookup name with
    | some body => some body
    | none => lookup rest name

/-- controller.send(name, ...): the method lookup finds, run on the
    arguments, or none for NoMethodError. -/
def send (chain : List (Table N A R)) (name : N) (args : A) : Option R :=
  (lookup chain name).map (fun body => body args)

/-- The def of a name in the HelperMethods module: the one helper_method
    wrote, or another that a file of the app wrote again. -/
inductive ModuleDef (A R : Type) where
  | forward
  | writtenAgain (body : A → R)

/-- A view's call of the helper, on the view's controller. -/
def helper (def_ : ModuleDef A R) (controller : List (Table N A R)) (name : N) (args : A) : Option R :=
  match def_ with
  | .forward => send controller name args
  | .writtenAgain body => some (body args)

/-- The helper gives exactly what the controller's own method of the
    name gives, wherever in the chain it is defined. -/
theorem helper_gives_what_the_controller_gives (controller : List (Table N A R)) (name : N) (args : A) :
    helper .forward controller name args = send controller name args := rfl

/-- A subclass's def of the name answers ahead of its superclass's. -/
theorem an_override_answers_first (sub : Table N A R) (rest : List (Table N A R)) (name : N) (args : A)
    (body : A → R) (h : sub.lookup name = some body) :
    helper .forward (sub :: rest) name args = some (body args) := by
  simp [helper, send, lookup, h]

end

/-- A def written again in the module gives what that def gives. -/
theorem a_def_written_again_breaks_it :
    helper (.writtenAgain (fun _ => 2)) [[(0, fun (_ : Unit) => 1)]] 0 () ≠
      send [[(0, fun (_ : Unit) => 1)]] 0 () := by decide

/-- The module mixed into the view of another controller calls that
    controller's method of the name. -/
theorem another_controller_breaks_it :
    helper .forward [[(0, fun (_ : Unit) => 2)]] 0 () ≠ send [[(0, fun (_ : Unit) => 1)]] 0 () := by decide

/-- What the conformance saw: for each kind of call, whether the view's
    helper gave the very object the controller's method gave. -/
def agrees (same : List Bool) : Bool := !same.isEmpty && same.all id

theorem agrees_sound (same : List Bool) (h : agrees same = true) : ∀ seen ∈ same, seen = true := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, id] at h
  exact h.2

end Sigfactory.HelperMethods

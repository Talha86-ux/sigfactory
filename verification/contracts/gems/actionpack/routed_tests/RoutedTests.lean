/- The route helpers a test of Action Dispatch answers, for every
   application.

   An integration test, and any class that includes its runner, passes a
   name it does not define to its integration session through
   method_missing when the session responds to it. The session's class
   includes `app.routes.url_helpers`, so it holds every route helper of
   the app's routes, and the session is made once and kept. A system
   test passes such a name to its url_helpers object, which includes the
   route helpers of the test app, in the same way.

   So each of these tests answers every route helper of the app with
   what the helper gives (`answers_every_route_helper`), unless the test
   class defines the name itself first, which `a_def_of_its_own_comes_first`
   shows and the contract's assumption rules out. A helper gives the
   path of its route with the arguments in place (`path`). Ruby decodes
   the observations of one run. -/
namespace Sigfactory.RoutedTests

/-- A part of a route's pattern: a literal segment or a parameter. -/
inductive Segment where
  | literal (text : String)
  | param
  deriving DecidableEq

/-- The path a route helper gives: each segment after a slash, each
    parameter filled from the arguments in order. -/
def path : List Segment → List String → String
  | [], _ => ""
  | .literal text :: rest, args => "/" ++ text ++ path rest args
  | .param :: rest, arg :: args => "/" ++ arg ++ path rest args
  | .param :: rest, [] => "/" ++ path rest []

section
variable {N : Type} [DecidableEq N]

/-- The route helpers of the app's routes: each name with its route. -/
abbrev Helpers (N : Type) := List (N × List Segment)

/-- The object the test passes names to (the integration session, or the
    system test's url_helpers): what it answers for a name, given the
    route helpers it includes. -/
def target (helpers : Helpers N) (name : N) (args : List String) : Option String :=
  (helpers.lookup name).map (fun route => path route args)

/-- A test's call of a name: its own method first, else method_missing,
    which passes the name to the target when the target responds. -/
def call (own : N → Option (List String → String)) (helpers : Helpers N) (name : N) (args : List String) :
    Option String :=
  match own name with
  | some body => some (body args)
  | none => target helpers name args

/-- Each route helper of the app answers with the path of its route,
    when the test class defines the name not itself. -/
theorem answers_every_route_helper (own : N → Option (List String → String)) (helpers : Helpers N)
    (name : N) (route : List Segment) (args : List String) (hown : own name = none)
    (hroute : helpers.lookup name = some route) : call own helpers name args = some (path route args) := by
  simp [call, target, hown, hroute]

/-- A name the routes do not give is no route helper: the test raises. -/
theorem no_route_no_answer (own : N → Option (List String → String)) (helpers : Helpers N) (name : N)
    (args : List String) (hown : own name = none) (hroute : helpers.lookup name = none) :
    call own helpers name args = none := by
  simp [call, target, hown, hroute]

end

/-- A def of the test class's own answers ahead of the route helper. -/
theorem a_def_of_its_own_comes_first :
    call (fun (n : Nat) => if n = 0 then some (fun _ => "own") else none) [(0, [.literal "shelves", .param])] 0 ["3"] ≠
      some (path [.literal "shelves", .param] ["3"]) := by decide

/-- The conformance's route: `get "/shelves/:id", as: :shelf`. -/
def shelf : List Segment := [.literal "shelves", .param]

/-- What the conformance saw: each kind of test gave the path the model
    gives for the route with the argument 3. -/
def agrees (paths : List String) : Bool :=
  !paths.isEmpty && paths.all (fun given => decide (given = path shelf ["3"]))

theorem agrees_sound (paths : List String) (h : agrees paths = true) : ∀ given ∈ paths, given = path shelf ["3"] := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact h.2

end Sigfactory.RoutedTests

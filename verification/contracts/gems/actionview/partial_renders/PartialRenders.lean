/- The view a partial runs in when Action View renders it by a literal
   name, for every application.

   A template's `render` hands its own view (`self`) to the renderer,
   which hands it unchanged through `render_partial_to_object` to the
   partial renderer, the object renderer, or the collection renderer,
   each of which calls the template's `render` with that view, once per
   item for a collection. A controller's or a mailer's `render` makes
   one view with `view_context`, an instance of its `view_context_class`
   built with its `view_assigns`, and hands that view down the same way.

   So a partial runs with the view that rendered it (`runs_with_its_view`)
   or with the one view context of the controller that did
   (`runs_with_the_view_context`); a variable a template reads holds what
   the controller wrote (`assigned_reads_the_controller`); and a bare name
   is looked for in the controller's prefixes, its own path first
   (`prefixes_start_with_its_own`, `bare_name_first_prefix`). Ruby decodes
   the observations of one run. -/
namespace Sigfactory.PartialRenders

/-- The forms of a render by a literal name. -/
inductive Form where
  | bare
  | «partial»
  | object
  | collection
  deriving DecidableEq

section
variable {V C K X : Type}

/-- The views the partial's template renders with, for a render through
    `form` from the view `view`: one for each item of a collection, else
    one. Each renderer passes the context it was given. -/
def renderFrom (view : V) : Form → Nat → List V
  | .collection, items => List.replicate items view
  | _, _ => [view]

/-- A partial rendered from a view runs with that very view, in every
    form. -/
theorem runs_with_its_view (view : V) (form : Form) (items : Nat) :
    ∀ ran ∈ renderFrom view form items, ran = view := by
  intro ran h
  cases form <;> simp [renderFrom] at h <;> first | exact h | exact h.2

/-- A controller's render: the one view `view_context` makes, handed
    down as a view's own render hands its view. -/
def renderFromController (viewContext : C → V) (controller : C) (form : Form) (items : Nat) : List V :=
  renderFrom (viewContext controller) form items

/-- A partial a controller renders runs with the controller's view
    context, in every form. -/
theorem runs_with_the_view_context (viewContext : C → V) (controller : C) (form : Form) (items : Nat) :
    ∀ ran ∈ renderFromController viewContext controller form items, ran = viewContext controller :=
  runs_with_its_view _ form items

/-- `view_assigns` read back by `assign`: the view's variable at a name
    is the controller's variable at that name. -/
def assigned (controllerVariable : K → Option X) : K → Option X :=
  fun name => controllerVariable name

theorem assigned_reads_the_controller (controllerVariable : K → Option X) (name : K) :
    assigned controllerVariable name = controllerVariable name := rfl

end

section
variable {P N : Type}

/-- `_prefixes`: the class's own `controller_path`, then its
    superclass's prefixes, ending with the class whose superclass is
    abstract. The list is the class and its ancestors, each with its
    path and whether it is abstract. -/
def prefixes : List (P × Bool) → List P
  | [] => []
  | [(path, _)] => [path]
  | (path, _) :: (above, abstract) :: rest =>
    if abstract then [path] else path :: prefixes ((above, abstract) :: rest)

theorem prefixes_start_with_its_own (path : P) (abstract : Bool) (rest : List (P × Bool)) :
    (prefixes ((path, abstract) :: rest)).head? = some path := by
  cases rest with
  | nil => rfl
  | cons next more => obtain ⟨above, abs⟩ := next; cases abs <;> rfl

/-- `find_template` for a name with no slash: the first prefix that
    holds the partial. -/
def findBare (holds : P → N → Bool) (name : N) : List P → Option P
  | [] => none
  | first :: rest => if holds first name then some first else findBare holds name rest

/-- A bare name finds the partial in the first prefix that holds it, so
    the controller's own path wins over application. -/
theorem bare_name_first_prefix (holds : P → N → Bool) (name : N) (first : P) (rest : List P)
    (h : holds first name = true) : findBare holds name (first :: rest) = some first := by
  simp [findBare, h]

end

/-- The conformance's controllers: boards under application under the
    abstract ActionController::Base. -/
def boards : List (String × Bool) := [("boards", false), ("application", false), ("", true)]

/-- What the conformance saw: every form ran the partial with the view
    that rendered it, from a view and from a controller, a template read
    the names its controller wrote, and a bare name was looked for in
    the prefixes the model gives. Ruby hands the forms in the order
    bare, partial, object, collection. -/
def agrees (view controller : List Bool) (assigned : Bool) (seen : List String) : Bool :=
  view.length = 4 && view.all id && controller.length = 4 && controller.all id && assigned &&
    decide (seen = prefixes boards)

theorem agrees_sound (view controller : List Bool) (assigned : Bool) (seen : List String)
    (h : agrees view controller assigned seen = true) :
    (∀ ran ∈ view, ran = true) ∧ (∀ ran ∈ controller, ran = true) ∧ assigned = true ∧ seen = prefixes boards := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq, id] at h
  exact ⟨h.1.1.1.1.2, h.1.1.2, h.1.2, h.2⟩

end Sigfactory.PartialRenders

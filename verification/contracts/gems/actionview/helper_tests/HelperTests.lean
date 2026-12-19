/- The helper module a test of Action View includes, for every
   application.

   When Ruby makes the first instance of a direct subclass of
   ActionView::TestCase, `new` calls `include_helper_modules!`, which
   includes `helper_class` when it is set. `helper_class` is the module
   `tests` named, else `determine_default_helper_class` of the test's
   name: the name split at `::`, then, while parts are left, `Test`
   taken off the end of the last part, the constant of the parts kept
   when it is a module and no class, else the last part dropped.

   So the module a test is read with is the one `tests` names
   (`tests_comes_first`), and otherwise always a module of the app that
   the test's own name leads to (`default_is_a_module`,
   `own_name_first`), or none (`no_module_none`). A class on the way is
   passed over (`a_class_is_passed_over`). Ruby decodes the observations
   of one run, with each name already split at `::`. -/
namespace Sigfactory.HelperTests

/-- What a constant of the app is: a module, or a class. -/
inductive Kind where
  | module
  | klass
  deriving DecidableEq

/-- A part of a name, as its characters: String's own equality would
    bring a classical axiom into every theorem. -/
abbrev Part := List Char

/-- A constant's path: its name split at `::`. -/
abbrev Path := List Part

/-- The constants the app defines, by path. -/
abbrev Env := List (Path × Kind)

/-- `names.last.sub!(/Test$/, "")`: `Test` taken off the end, once. -/
def stripTest (part : Part) : Part :=
  if part.drop (part.length - 4) = ['T', 'e', 's', 't'] ∧ 4 ≤ part.length then
    part.take (part.length - 4)
  else part

/-- `Module === constant && !(Class === constant)`. -/
def isModule (env : Env) (path : Path) : Bool :=
  env.lookup path == some .module

/-- The loop of `determine_constant_from_test_name`, over the parts last
    first: take `Test` off the last, keep the constant when it is a
    module, else drop the last and go on. -/
def search (env : Env) : List Part → Option Path
  | [] => none
  | last :: outer =>
    let candidate := outer.reverse ++ [stripTest last]
    if isModule env candidate then some candidate else search env outer

/-- `determine_default_helper_class(name)`. -/
def default (env : Env) (name : Path) : Option Path := search env name.reverse

/-- `helper_class`: the module `tests` set, else the default. The
    module `include_helper_modules!` includes. -/
def included (env : Env) (tests : Option Path) (name : Path) : Option Path :=
  match tests with
  | some named => some named
  | none => default env name

/-- A test that calls `tests` includes the module it names. -/
theorem tests_comes_first (env : Env) (named name : Path) :
    included env (some named) name = some named := rfl

theorem search_is_a_module (env : Env) : ∀ (parts : List Part) (found : Path),
    search env parts = some found → isModule env found = true
  | [], _, h => by simp [search] at h
  | last :: outer, found, h => by
    simp only [search] at h
    split at h
    · cases h; assumption
    · exact search_is_a_module env outer found h

/-- With no `tests`, what a test includes is a module of the app, never
    a class or a name the app does not define. -/
theorem default_is_a_module (env : Env) (name found : Path) (h : included env none name = some found) :
    isModule env found = true :=
  search_is_a_module env name.reverse found h

/-- When the test's own name, with `Test` taken off, is a module of the
    app, the test includes that module. -/
theorem own_name_first (env : Env) (outer : Path) (last : Part)
    (h : isModule env (outer ++ [stripTest last]) = true) :
    included env none (outer ++ [last]) = some (outer ++ [stripTest last]) := by
  simp [included, default, search, h]

theorem search_none (env : Env) : ∀ parts : List Part,
    (∀ p : Path, p.length ≤ parts.length → isModule env p = false) → search env parts = none
  | [], _ => rfl
  | last :: outer, h => by
    have hm := h (outer.reverse ++ [stripTest last]) (by simp)
    simp only [search, hm]
    exact search_none env outer (fun p hp => h p (by simp; omega))

/-- When no path as long as the name or shorter is a module of the app,
    the test includes none. -/
theorem no_module_none (env : Env) (name : Path)
    (h : ∀ p : Path, p.length ≤ name.length → isModule env p = false) :
    included env none name = none :=
  search_none env name.reverse (by simpa using h)

/-- The app of the conformance: two modules and a class. -/
def world : Env := [(["ShelfHelper".toList], .module), (["Admin".toList], .module), (["Cart".toList], .klass)]

/-- A class the name leads to is passed over: `CartTest` includes none. -/
theorem a_class_is_passed_over : included world none ["CartTest".toList] = none := by decide

/-- The tests of the conformance that call `tests`, with the module. -/
def named : List (Path × Path) := [(["PricesTest".toList], ["ShelfHelper".toList])]


/-- A name as Ruby hands it: its parts as Strings. -/
def decode (name : List String) : Path := name.map String.toList

/-- What the conformance saw: each test, by its split name, includes
    the module the model gives, or none. -/
def agrees (rows : List (List String × Option (List String))) : Bool :=
  !rows.isEmpty && rows.all (fun (name, seen) =>
    decide (included world (named.lookup (decode name)) (decode name) = seen.map decode))

theorem agrees_sound (rows : List (List String × Option (List String))) (h : agrees rows = true) :
    ∀ row ∈ rows, included world (named.lookup (decode row.1)) (decode row.1) = row.2.map decode := by
  intro row hrow
  simp only [agrees, Bool.and_eq_true, List.all_eq_true] at h
  exact of_decide_eq_true (h.2 row hrow)

end Sigfactory.HelperTests

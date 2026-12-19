/- What `RSpec::Matchers#method_missing` makes of a name, for every
   application.

   `method_missing` makes a `BuiltIn::BePredicate` for a name that
   `BE_PREDICATE_REGEX` (`be_`, then `a_` or `an_` or nothing) matches,
   a `BuiltIn::Has` for one that `HAS_REGEX` (`have_`) matches, and
   calls `super`, which raises NoMethodError, for any other. The
   matcher calls the predicate the rest of the name gives: `rest?` for
   `be_`, `has_rest?` for `have_`.

   The model takes a name as a list of characters, so no String is
   involved. For every rest, a `be_` name makes a BePredicate
   (`be_names_make_a_be_predicate`), a `have_` name a Has
   (`have_names_make_a_has`), and a name with neither prefix raises
   (`other_names_raise`); `be_a_` and `be_an_` call the predicate of the
   rest (`articles_are_dropped`). Ruby decodes what the conformance saw. -/
namespace Sigfactory.PredicateMatchers

/-- What method_missing makes of a name. -/
inductive Made where
  | bePredicate | has | noMethod
  deriving DecidableEq, Repr

def be_ : List Char := ['b', 'e', '_']
def have_ : List Char := ['h', 'a', 'v', 'e', '_']
def a_ : List Char := ['a', '_']
def an_ : List Char := ['a', 'n', '_']

def made (name : List Char) : Made :=
  if be_.isPrefixOf name then .bePredicate
  else if have_.isPrefixOf name then .has
  else .noMethod

/-- The rest after a prefix, when the name has it. -/
def after (start name : List Char) : Option (List Char) :=
  if start.isPrefixOf name then some (name.drop start.length) else none

/-- The predicate the matcher calls, without its question mark. -/
def predicate (name : List Char) : Option (List Char) :=
  match after be_ name with
  | some rest => some ((after an_ rest).getD ((after a_ rest).getD rest))
  | none => (after have_ name).map (['h', 'a', 's', '_'] ++ ·)

theorem be_names_make_a_be_predicate (rest : List Char) : made (be_ ++ rest) = .bePredicate := by
  simp [made, be_]

theorem have_names_make_a_has (rest : List Char) : made (have_ ++ rest) = .has := by
  simp [made, be_, have_]

theorem other_names_raise (name : List Char) (nb : be_.isPrefixOf name = false) (nh : have_.isPrefixOf name = false) :
    made name = .noMethod := by
  simp [made, nb, nh]

theorem articles_are_dropped (rest : List Char) :
    predicate (be_ ++ an_ ++ rest) = some rest ∧ predicate (be_ ++ a_ ++ ['x'] ++ rest) = some ('x' :: rest) := by
  simp [predicate, after, be_, an_, a_]

/-- The forms the conformance calls, each with the name it uses. -/
inductive Form where
  | beX | beAX | beAnX | haveX | other
  deriving DecidableEq, Repr

def sample : Form → List Char
  | .beX => "be_ready".toList
  | .beAX => "be_a_ready".toList
  | .beAnX => "be_an_ready".toList
  | .haveX => "have_parts".toList
  | .other => "sigfactory_other".toList

/-- The checker `certify` asks about one run: what each form made,
    whether its matcher matched by calling the predicate (none for a
    form that made none), and whether the object responds to it (none
    where the conformance did not ask). Every form is there. -/
def agrees (rows : List (Form × Made × Option Bool × Option Bool)) : Bool :=
  [Form.beX, .beAX, .beAnX, .haveX, .other].all (fun form => rows.any (·.1 == form)) &&
    rows.all (fun (form, seen, matched, responds) =>
      seen == made (sample form) &&
        matched == (if seen == .noMethod then none else some true) &&
        responds.all (· == (seen != .noMethod)))

theorem agrees_sound (rows : List (Form × Made × Option Bool × Option Bool)) (h : agrees rows = true) :
    ∀ row ∈ rows, row.2.1 = made (sample row.1) := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true] at h
  intro row mem
  have := h.2 row mem
  obtain ⟨form, seen, matched, responds⟩ := row
  simp_all

end Sigfactory.PredicateMatchers

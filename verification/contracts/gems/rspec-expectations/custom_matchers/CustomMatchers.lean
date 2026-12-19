/- What a matcher that a spec defines by name runs on and gives, for
   every application.

   `RSpec::Matchers::DSL#define` defines a method of the name on
   `RSpec::Matchers` that makes a `DSL::Matcher` with the arguments, and
   `Matcher#initialize` runs the declaration block with `class_exec` on
   the matcher's singleton class, so a def there belongs to that matcher
   alone. The match and failure message macros define methods whose
   bodies call the user's blocks with the matcher as self.
   `define_negated_matcher` makes a matcher whose `matches?` is the
   negation of the base matcher's.

   The model takes the self of each block (`selfOf`), and a matcher as
   a function from the actual value to whether it matches. For every
   block kind the self is the matcher or its singleton class
   (`blocks_run_on_the_matcher`), and the negated matcher gives the
   negation for every value (`negated_is_not`). Ruby decodes what the
   conformance saw. -/
namespace Sigfactory.CustomMatchers

/-- The blocks of a definition. -/
inductive Block where
  | declaration | match | failureMessage
  deriving DecidableEq, Repr

/-- What a block runs on: the matcher's singleton class, or the matcher. -/
inductive Receiver where
  | singleton | matcher
  deriving DecidableEq, Repr

def selfOf : Block → Receiver
  | .declaration => .singleton
  | .match | .failureMessage => .matcher

theorem blocks_run_on_the_matcher (block : Block) :
    selfOf block = .singleton ∨ selfOf block = .matcher := by
  cases block <;> simp [selfOf]

/-- `define_negated_matcher`: the negation of the base matcher. -/
def negated (base : V → Bool) : V → Bool := fun actual => !base actual

theorem negated_is_not (base : V → Bool) (actual : V) : negated base actual = !base actual := rfl

theorem negated_twice_is_the_base (base : V → Bool) : negated (negated base) = base := by
  funext actual
  simp [negated]

/-- The checker `certify` asks about one run: the defined matcher
    matched its value, the negated one matched another value, and the
    blocks ran on the receivers `selfOf` names. -/
def agrees (positive negative receivers : Bool) : Bool := positive && negative && receivers

theorem agrees_sound (positive negative receivers : Bool) (h : agrees positive negative receivers = true) :
    positive = true ∧ negative = true ∧ receivers = true := by
  simp only [agrees, Bool.and_eq_true] at h
  exact ⟨h.1.1, h.1.2, h.2⟩

end Sigfactory.CustomMatchers

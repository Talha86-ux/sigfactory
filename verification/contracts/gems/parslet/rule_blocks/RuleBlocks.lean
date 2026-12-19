/- What self and the argument are in a Parslet rule's block, for every
   application.

   `Parslet::ClassMethods#rule` defines an instance method whose body
   wraps the block in `proc { self.instance_eval(&definition) }`, where
   self is the parser the method runs on, and keeps an
   `Atoms::Entity` of it per parser. `instance_eval` runs the block with
   self the parser and passes the parser as its one argument, and
   `Entity#parslet` is `@parslet ||= @block.call`: the block runs on the
   first parse and not again.

   The model takes a block as a function of its self and its argument.
   For every block and every parser, the rule runs it with both the
   parser (`the_block_sees_the_parser`), and two parses run it once
   (`two_parses_run_it_once`). Ruby decodes what the conformance saw. -/
namespace Sigfactory.RuleBlocks

variable {P R : Type}

/-- The rule's method on parser `p`: `instance_eval` of the block. -/
def run (block : P → P → R) (p : P) : R := block p p

theorem the_block_sees_the_parser (p : P) : run (fun self argument => (self, argument)) p = (p, p) := rfl

theorem run_is_the_block_on_the_parser (block : P → P → R) (p : P) : run block p = block p p := rfl

/-- `@parslet ||= @block.call`: the value, the kept value after, and how
    many times the block ran. -/
def parslet (block : P → P → R) (p : P) (kept : Option R) (ran : Nat) : R × Option R × Nat :=
  match kept with
  | some value => (value, kept, ran)
  | none => let value := run block p; (value, some value, ran + 1)

theorem two_parses_run_it_once (block : P → P → R) (p : P) :
    let first := parslet block p none 0
    (parslet block p first.2.1 first.2.2).2.2 = 1 := rfl

/-- The parsers the conformance parses with. -/
inductive Label where
  | parser | another | subclass | other
  deriving DecidableEq, Repr

/-- The checker `certify` asks about one run: for each parser, whether
    the block ran with self the parser, got it as its argument, and ran
    once over two parses. Every parser of the model is there. -/
def agrees (rows : List (Label × Bool × Bool × Bool)) : Bool :=
  [Label.parser, .another, .subclass].all (fun label => rows.any (·.1 == label)) &&
    rows.all (fun (label, self, argument, once) => label != .other && self && argument && once)

theorem agrees_sound (rows : List (Label × Bool × Bool × Bool)) (h : agrees rows = true) :
    ∀ row ∈ rows, row.2 = (true, true, true) := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true] at h
  intro row mem
  have := h.2 row mem
  obtain ⟨label, self, argument, once⟩ := row
  simp_all

end Sigfactory.RuleBlocks

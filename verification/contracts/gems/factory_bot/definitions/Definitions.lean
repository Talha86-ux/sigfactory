/- What FactoryBot's definition blocks run on, and what the proxy does
   with a name it answers in method_missing, for every application.

   `DSL.run` runs define's block with `instance_eval` on a new DSL, and
   `DSL#factory`, `Trait#initialize`, and `DefinitionProxy#transient`
   run theirs on a DefinitionProxy, a child factory's too. An
   attribute's block runs with `instance_exec` on the evaluator,
   initialize_with's on the attribute hash decorator, and a callback's on
   a syntax runner (`selfOf`).

   `DefinitionProxy#method_missing` reads the first argument: nil or
   none declares an attribute, a hash that has the key factory declares
   an association (which raises with a block), and anything else raises
   NoMethodError (`outcome`). The type the contract writes for such a
   name accepts no argument or nil with a block or none, and a hash with
   no block (`accepts`). Every call that declares something is accepted
   (`every_declaring_call_is_accepted`), so the type refuses no call
   that works; a hash without the key factory is accepted and raises,
   which only the hash's keys say (`a_hash_without_factory_is_accepted`).
   Ruby decodes what the conformance saw. -/
namespace Sigfactory.Definitions

/-- The blocks of a definition file. -/
inductive Block where
  | define | factory | trait | child | transient | dslTrait | attribute | initializeWith | after | other
  deriving DecidableEq, Repr

/-- The classes a block can run on. -/
inductive Cls where
  | dsl | proxy | evaluator | attributeHash | syntaxRunner | other
  deriving DecidableEq, Repr

/-- The self of each block, as the marker lines run it. -/
def selfOf : Block → Cls
  | .define => .dsl
  | .factory | .trait | .child | .transient | .dslTrait => .proxy
  | .attribute => .evaluator
  | .initializeWith => .attributeHash
  | .after => .syntaxRunner
  | .other => .other

/-- The first argument of a call the proxy answers in method_missing. -/
inductive Arg where
  | none | nil
  | hash (factory : Bool)
  | other
  deriving DecidableEq, Repr

inductive Outcome where
  | declared | noMethod | associationError
  deriving DecidableEq, Repr

/-- `method_missing`, with whether the call passes a block. -/
def outcome : Arg → Bool → Outcome
  | .none, _ | .nil, _ => .declared
  | .hash true, false => .declared
  | .hash true, true => .associationError
  | .hash false, _ | .other, _ => .noMethod

/-- The written type: `(?nil, *untyped) ?{ ... } -> untyped |
    (::Hash[untyped, untyped], *untyped) -> untyped`. -/
def accepts : Arg → Bool → Bool
  | .none, _ | .nil, _ => true
  | .hash _, block => !block
  | .other, _ => false

theorem every_declaring_call_is_accepted (arg : Arg) (block : Bool) (h : outcome arg block = .declared) :
    accepts arg block = true := by
  cases arg with
  | none | nil => rfl
  | hash factory => cases factory <;> cases block <;> simp_all [outcome, accepts]
  | other => simp [outcome] at h

theorem a_refused_call_raises (arg : Arg) (block : Bool) (h : accepts arg block = false) :
    outcome arg block ≠ .declared := fun d => by
  simp [every_declaring_call_is_accepted arg block d] at h

theorem a_hash_without_factory_is_accepted : accepts (.hash false) false = true ∧ outcome (.hash false) false = .noMethod :=
  ⟨rfl, rfl⟩

/-- The checker `certify` asks about one run: the self the conformance
    saw in each block, and what each first argument did with no block.
    Every block and every argument of the model is there. -/
def agrees (selves : List (Block × Cls)) (arguments : List (Arg × Outcome)) : Bool :=
  [Block.define, .factory, .trait, .child, .transient, .dslTrait, .attribute, .initializeWith, .after].all
      (fun block => selves.any (·.1 == block)) &&
    selves.all (fun (block, cls) => block != .other && cls == selfOf block) &&
    [Arg.none, .nil, .hash true, .hash false, .other].all (fun arg => arguments.any (·.1 == arg)) &&
    arguments.all (fun (arg, seen) => seen == outcome arg false)

theorem agrees_sound (selves : List (Block × Cls)) (arguments : List (Arg × Outcome))
    (h : agrees selves arguments = true) :
    (∀ row ∈ selves, row.2 = selfOf row.1) ∧ ∀ row ∈ arguments, row.2 = outcome row.1 false := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true] at h
  refine ⟨fun row mem => ?_, fun row mem => ?_⟩
  · have := h.1.1.2 row mem
    simp only [beq_iff_eq] at this
    exact this.2
  · simpa using h.2 row mem

end Sigfactory.Definitions

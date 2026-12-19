/- What build, create, and build_stubbed give for a factory, for every
   application.

   `FactoryRunner#run` finds the factory, adds the traits, and runs it
   with the strategy. `AttributeAssigner#object` makes the instance with
   the factory's constructor, FactoryBot's own being `new` on the build
   class, which Active Record's `new` makes a record of the class or of a
   subclass. `Strategy::Create#result` then runs `to_create`, FactoryBot's
   own being `save!`, and the after create callbacks; build gives the
   instance unsaved, and build_stubbed a stubbed one.

   The model keeps of a factory whether it keeps FactoryBot's own
   constructor and to_create and whether it has an after create
   callback, and a trait as a change to those three. The contract's kind
   for a call (`kind`) is none (untyped) where the constructor is the
   factory's own, a saved record for create with FactoryBot's to_create
   and no callback, a saved record that a callback may have changed with
   one, and a record that may not be saved else. Each kind holds of what
   the run gives (`kind_holds`), and traits that change none of the three
   keep the kind (`traits_that_change_nothing_keep_it`). Ruby decodes
   what the conformance saw. -/
namespace Sigfactory.Strategies

/-- What a factory keeps of FactoryBot's own. -/
structure Factory where
  ownConstructor : Bool
  ownToCreate : Bool
  afterCreate : Bool
  deriving DecidableEq, Repr

inductive Strategy where
  | build | create | stub
  deriving DecidableEq, Repr

/-- What a call gives: a record of the build class in some state, a
    value the factory's own constructor made, or a raise. -/
inductive State where
  | fresh | stubbed | saved | destroyed | notRecord | raised
  deriving DecidableEq, Repr

/-- The contract's kinds. -/
inductive Kind where
  | saved | calledBack | unsaved
  deriving DecidableEq, Repr

def kind (strategy : Strategy) (factory : Factory) : Option Kind :=
  if !factory.ownConstructor then none
  else if strategy = .create && factory.ownToCreate then
    some (if factory.afterCreate then .calledBack else .saved)
  else some .unsaved

/-- The states a kind allows: a raise gives no value, so every kind
    allows it. -/
def allows : Option Kind → State → Bool
  | none, _ => true
  | some _, .raised => true
  | some .saved, state => state == .saved
  | some .calledBack, state | some .unsaved, state => state != .notRecord

/-- A run: the states the marker lines can give. A callback may change
    the saved record, and the factory's own to_create may do anything
    to it, but each keeps it a record of the class. -/
def gives (strategy : Strategy) (factory : Factory) : List State :=
  if !factory.ownConstructor then [.notRecord, .fresh, .saved, .raised]
  else match strategy with
    | .build => [.fresh, .raised]
    | .stub => [.stubbed, .raised]
    | .create =>
      if factory.ownToCreate then
        (if factory.afterCreate then [.saved, .destroyed, .fresh, .raised] else [.saved, .raised])
      else [.fresh, .saved, .destroyed, .raised]

theorem kind_holds (strategy : Strategy) (factory : Factory) :
    ∀ state ∈ gives strategy factory, allows (kind strategy factory) state = true := by
  rcases factory with ⟨c, t, a⟩
  cases strategy <;> cases c <;> cases t <;> cases a <;> decide

/-- A trait: what it sets of the three, none where it leaves one. -/
structure Trait where
  constructor : Option Bool
  toCreate : Option Bool
  afterCreate : Option Bool

def Trait.apply (factory : Factory) (trait : Trait) : Factory :=
  { ownConstructor := trait.constructor.getD factory.ownConstructor,
    ownToCreate := trait.toCreate.getD factory.ownToCreate,
    afterCreate := trait.afterCreate.getD factory.afterCreate }

theorem traits_that_change_nothing_keep_it (strategy : Strategy) (factory : Factory) (traits : List Trait)
    (h : ∀ trait ∈ traits, trait.constructor = none ∧ trait.toCreate = none ∧ trait.afterCreate = none) :
    kind strategy (traits.foldl Trait.apply factory) = kind strategy factory := by
  induction traits generalizing factory with
  | nil => rfl
  | cons trait rest ih =>
    obtain ⟨hc, ht, ha⟩ := h trait (List.mem_cons_self ..)
    simp only [List.foldl_cons]
    rw [ih _ (fun t m => h t (List.mem_cons_of_mem _ m))]
    simp [Trait.apply, hc, ht, ha]

/-- The calls the conformance makes, each a strategy on one of its
    factories, a trait of the first factory that skips the create, or a
    trait it cannot name. -/
inductive Case where
  | build | buildStubbed | create | createList | createPair | skipCreate | afterCreate | traited
  | untraitedOverrides | unregisteredTrait | initializeWith
  deriving DecidableEq, Repr

def plain : Factory := ⟨true, true, false⟩

/-- Each case's strategy and factory, after its traits; none for a trait
    the factory cannot name, which raises before anything is built. -/
def call : Case → Option (Strategy × Factory)
  | .build => some (.build, plain)
  | .buildStubbed => some (.stub, plain)
  | .create | .createList | .createPair => some (.create, plain)
  | .skipCreate | .traited => some (.create, ⟨true, false, false⟩)
  | .afterCreate | .untraitedOverrides => some (.create, ⟨true, true, true⟩)
  | .unregisteredTrait => none
  | .initializeWith => some (.build, ⟨false, true, false⟩)

def cases : List Case :=
  [.build, .buildStubbed, .create, .createList, .createPair, .skipCreate, .afterCreate, .traited,
   .untraitedOverrides, .unregisteredTrait, .initializeWith]

/-- The checker `certify` asks about one run: every case was seen, and
    each seen state is one the model's run gives and the case's kind
    allows. -/
def agrees (seen : List (Case × State)) : Bool :=
  cases.all (fun c => seen.any (·.1 == c)) &&
    seen.all (fun (c, state) =>
      match call c with
      | none => state == .raised
      | some (strategy, factory) => (gives strategy factory).contains state && allows (kind strategy factory) state)

theorem agrees_sound (seen : List (Case × State)) (h : agrees seen = true) :
    ∀ row ∈ seen, ∀ strategy factory, call row.1 = some (strategy, factory) →
      row.2 ∈ gives strategy factory ∧ allows (kind strategy factory) row.2 = true := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true] at h
  intro row mem strategy factory hc
  have := h.2 row mem
  simp only [hc, Bool.and_eq_true, List.contains_iff_mem] at this
  exact this

end Sigfactory.Strategies

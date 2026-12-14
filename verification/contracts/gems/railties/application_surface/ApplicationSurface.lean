import Std

namespace Sigfactory.ApplicationSurface

def application (cached registered : Option String) : Option String :=
  cached.or registered

theorem preboot_has_no_application : application none none = none := rfl

theorem registered_application_present (name : String) :
    application none (some name) = some name := rfl

theorem cached_application_preserved (name : String) (registered : Option String) :
    application (some name) registered = some name := rfl

def routeMethod {α : Type} (declared included : Option α) : Option α :=
  declared.or included

theorem included_helper_available {α : Type} (method : α) :
    routeMethod none (some method) = some method := rfl

theorem local_helper_takes_precedence {α : Type} (method : α) (included : Option α) :
    routeMethod (some method) included = some method := rfl

def assign {α : Type} (storage : String → Option α) (slot : String) (value : α) : String → Option α :=
  fun key => if key = slot then some value else storage key

theorem assignment_stores_argument {α : Type} (storage : String → Option α) (slot : String) (value : α) :
    assign storage slot value slot = some value := by
  simp [assign]

def forward {α β : Type} (lookup : String → Option (α → β)) (target : String) (input : α) : Option β :=
  (lookup target).map (fun call => call input)

theorem forwarding_preserves_result {α β : Type} (lookup : String → Option (α → β))
    (target : String) (call : α → β) (input : α) (h : lookup target = some call) :
    forward lookup target input = some (call input) := by
  simp [forward, h]

/-! The application surface signatures, for every application.

`observed` holds the conformance flags and the method signatures derived from
the application's routes, config assignments, included routes, and forwarders.
`written` holds the method signatures decoded from the written RBS. -/

structure MethodSig where
  owner : String
  singleton : Bool
  name : String
  overloads : List String
  deriving DecidableEq

structure Observed where
  beforeBoot : Bool
  afterBoot : Bool
  routeModule : Bool
  dynamicOption : Bool
  hasPaths : Bool
  hasOptions : Bool
  methods : List MethodSig
  deriving DecidableEq

structure Written where
  application : Option String
  routes : Option String
  urlHelpers : Option String
  config : Option String
  methods : List MethodSig
  deriving DecidableEq

def validApplication : Option String → Bool
  | some "() -> ::Rails::Application" => true
  | some "() -> (::Rails::Application & ::Rails::_ApplicationObject)" => true
  | _ => false

/-- The checker of written application surface signatures against conformance
observations and expected method specs: conformance flags hold, at least one of
paths or options is backed, the core application/routes/config signatures match,
and every expected method signature matches the written RBS. -/
def accepts (observed : Observed) (written : Written) : Bool :=
  observed.beforeBoot &&
  observed.afterBoot &&
  observed.routeModule &&
  observed.dynamicOption &&
  (observed.hasPaths || observed.hasOptions) &&
  validApplication written.application &&
  (!observed.hasPaths || (written.routes == some "() -> ::Rails::_ApplicationRoutes" &&
    written.urlHelpers == some "() -> (::Module & ::Rails::_ApplicationUrlHelpers)")) &&
  (!observed.hasOptions || written.config == some "() -> ::Rails::_ApplicationConfig") &&
  !observed.methods.isEmpty &&
  observed.methods.all (fun m => !m.overloads.isEmpty) &&
  (observed.methods == written.methods)

theorem accepted_conformance (observed : Observed) (written : Written)
    (h : accepts observed written = true) :
    observed.beforeBoot = true ∧
    observed.afterBoot = true ∧
    observed.routeModule = true ∧
    observed.dynamicOption = true := by
  simp only [accepts, Bool.and_eq_true] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, _⟩, _⟩, _⟩, _⟩, _⟩, _⟩, _⟩ := h
  exact ⟨h1, h2, h3, h4⟩

theorem accepted_application (observed : Observed) (written : Written)
    (h : accepts observed written = true) :
    validApplication written.application = true ∧
    (observed.hasPaths = true ∨ observed.hasOptions = true) := by
  simp only [accepts, Bool.and_eq_true, Bool.or_eq_true] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨_, hpo⟩, happ⟩, _⟩, _⟩, _⟩, _⟩, _⟩ := h
  exact ⟨happ, hpo⟩

theorem accepted_surfaces (observed : Observed) (written : Written)
    (h : accepts observed written = true) :
    (observed.hasPaths = true →
      written.routes = some "() -> ::Rails::_ApplicationRoutes" ∧
      written.urlHelpers = some "() -> (::Module & ::Rails::_ApplicationUrlHelpers)") ∧
    (observed.hasOptions = true →
      written.config = some "() -> ::Rails::_ApplicationConfig") := by
  simp only [accepts, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', beq_iff_eq] at h
  obtain ⟨⟨⟨⟨⟨_, hroutes⟩, hconfig⟩, _⟩, _⟩, _⟩ := h
  constructor
  · intro hp
    cases hroutes with
    | inl hfalse => simp [hp] at hfalse
    | inr hok => exact hok
  · intro ho
    cases hconfig with
    | inl hfalse => simp [ho] at hfalse
    | inr hok => exact hok

theorem accepted_methods (observed : Observed) (written : Written)
    (h : accepts observed written = true) :
    observed.methods ≠ [] ∧
    ∀ m, m ∈ observed.methods → m.overloads ≠ [] ∧ m ∈ written.methods := by
  simp only [accepts, Bool.and_eq_true, List.all_eq_true, beq_iff_eq] at h
  obtain ⟨⟨⟨_, hne⟩, hall⟩, heq⟩ := h
  constructor
  · intro hempty
    simp [hempty] at hne
  · intro m hm
    have hmo := hall m hm
    refine ⟨?_, heq ▸ hm⟩
    intro hempty
    simp [hempty] at hmo

end Sigfactory.ApplicationSurface

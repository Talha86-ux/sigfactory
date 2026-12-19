/- Which modules an RSpec group gets from rspec-rails, for every
   application.

   `RSpec::Rails.add_test_type_configurations` registers each group
   module with its type alone as the filter, and the matchers for every
   group. `infer_spec_type_from_file_location!` sets
   `metadata[:type] ||= type` from the folder the file is in, so a type
   the group names stays (`a_named_type_stays`) and the folder supplies
   a missing one (`the_folder_fills_a_missing_type`). A group module is
   a concern, and `Concern#append_features` includes each concern it
   depends on before the module itself, so method lookup reaches the
   module first and each dependency after it
   (`dependencies_come_after_the_module`). Ruby decodes what the
   conformance saw. -/
namespace Sigfactory.SpecGroups

variable {T M : Type}

/-- `metadata[:type] ||= type`. -/
def typeOf (named inferred : Option T) : Option T := named <|> inferred

theorem a_named_type_stays (named : T) (inferred : Option T) : typeOf (some named) inferred = some named := rfl

theorem the_folder_fills_a_missing_type (inferred : Option T) : typeOf none inferred = inferred := by
  cases inferred <;> rfl

/-- The ancestors after a group includes a concern `m` that depends on
    `deps`: each `include` puts a module right after the class. -/
def includeConcern (m : M) (deps : List M) (ancestors : List M) : List M := m :: (deps.reverse ++ ancestors)

theorem dependencies_come_after_the_module (m : M) (deps ancestors : List M) :
    (includeConcern m deps ancestors).head? = some m ∧ ∀ dep ∈ deps, dep ∈ (includeConcern m deps ancestors).tail := by
  refine ⟨rfl, fun dep mem => ?_⟩
  simp [includeConcern, mem]

/-- Two tables hold the same rows. -/
def same (seen typed : List (String × String)) : Bool := seen.all typed.contains && typed.all seen.contains

/-- The checker `certify` asks about one run: the modules every group
    gets, the module for each type, and the type for each folder, as the
    conformance saw them and as the contract types them, and the type a
    group named in a folder of another type kept. -/
def agrees (sharedSeen sharedTyped : List String) (groupsSeen groupsTyped foldersSeen foldersTyped : List (String × String))
    (named kept : String) (folder : String) : Bool :=
  sharedSeen == sharedTyped && same groupsSeen groupsTyped && same foldersSeen foldersTyped &&
    foldersTyped.any (fun (f, type) => f == folder && type != named) &&
    some kept == typeOf (some named) (foldersTyped.lookup folder)

theorem agrees_sound (sharedSeen sharedTyped : List String) (groupsSeen groupsTyped foldersSeen foldersTyped : List (String × String))
    (named kept folder : String) (h : agrees sharedSeen sharedTyped groupsSeen groupsTyped foldersSeen foldersTyped named kept folder = true) :
    sharedSeen = sharedTyped ∧ (∀ row ∈ groupsTyped, row ∈ groupsSeen) ∧ (∀ row ∈ foldersTyped, row ∈ foldersSeen) ∧ kept = named := by
  simp only [agrees, same, Bool.and_eq_true, beq_iff_eq, List.all_eq_true, List.contains_iff_mem] at h
  refine ⟨h.1.1.1.1, h.1.1.1.2.2, h.1.1.2.2, ?_⟩
  have := h.2
  simp [typeOf] at this
  exact this

end Sigfactory.SpecGroups

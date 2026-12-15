import Std

-- The model of a has_many through two direct collections. A bridge row
-- belongs to an owner; a source row hangs from a bridge row and is of the
-- target's model. The owner's collection reads the source rows whose
-- bridge row is one of the owner's.
namespace Sigfactory.ThroughAssociations

structure BridgeRow where
  id : Nat
  owner : Nat

structure ThroughRow where
  bridgeId : Nat
  model : String

def throughRows (owner : Nat) (bridges : List BridgeRow) (sources : List ThroughRow) : List ThroughRow :=
  sources.filter (fun row => bridges.any (fun bridge => bridge.owner == owner && bridge.id == row.bridgeId))

theorem through_row_preserves_links (owner : Nat) (target : String)
    (bridges : List BridgeRow) (sources : List ThroughRow) (row : ThroughRow)
    (typed : ∀ source ∈ sources, source.model = target)
    (selected : row ∈ throughRows owner bridges sources) :
    row.model = target ∧ ∃ bridge ∈ bridges, bridge.owner = owner ∧ bridge.id = row.bridgeId := by
  have kept := List.mem_filter.mp selected
  obtain ⟨bridge, present, linked⟩ := List.any_eq_true.mp kept.2
  exact ⟨typed row kept.1, bridge, present, by simpa using linked⟩

end Sigfactory.ThroughAssociations

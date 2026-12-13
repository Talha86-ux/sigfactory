-- A snapshot of an ordinary belongs_to lookup without a cached target.
-- Keys identify rows. The visible predicate includes association scopes.
import Std

namespace Sigfactory.Association

structure Database where
  key : Nat → Option Nat
  existsTarget : Nat → Bool
  visible : Nat → Bool

structure Record where
  id : Nat
  currentKey : Option Nat
  persisted : Bool

def read (db : Database) (record : Record) : Option Nat := do
  let key ← record.currentKey
  guard (db.existsTarget key && db.visible key)
  return key

def Fresh (db : Database) (record : Record) : Prop :=
  record.currentKey = db.key record.id

def NotNull (db : Database) (record : Record) : Prop :=
  ∃ k, db.key record.id = some k

def Referenced (db : Database) (record : Record) : Prop :=
  ∀ k, db.key record.id = some k → db.existsTarget k = true

def Visible (db : Database) (record : Record) : Prop :=
  ∀ k, db.key record.id = some k → db.visible k = true

theorem present {db : Database} {record : Record} (fresh : Fresh db record) :
    read db record ≠ none ↔
      NotNull db record ∧ Referenced db record ∧ Visible db record := by
  unfold Fresh at fresh
  unfold read NotNull Referenced Visible
  rw [fresh]
  cases db.key record.id with
  | none => simp
  | some k =>
    cases he : db.existsTarget k <;> cases hv : db.visible k <;> simp [he, hv, guard]

def saved : Record := ⟨1, some 2, true⟩
def shop : Database := ⟨fun _ => some 2, fun _ => true, fun _ => true⟩

-- Deleting the customer leaves the persisted foreign key unchanged.
example :
    let orphan := { shop with existsTarget := fun _ => false }
    saved.persisted = true ∧ Fresh orphan saved ∧ NotNull orphan saved ∧
      Visible orphan saved ∧ read orphan saved = none := by
  exact ⟨rfl, rfl, ⟨2, rfl⟩, fun _ _ => rfl, rfl⟩

-- A record that has not been saved has no key. Refusing that save does not
-- make the reader present. optional: false is not a premise of read.
example :
    let unsaved : Record := ⟨1, none, false⟩
    unsaved.persisted = false ∧ read shop unsaved = none := by
  exact ⟨rfl, rfl⟩

-- An unsaved assignment changes the in-memory key without changing the database.
example :
    let dirty := { saved with currentKey := none }
    dirty.persisted = true ∧ NotNull shop dirty ∧ Referenced shop dirty ∧
      Visible shop dirty ∧ read shop dirty = none := by
  exact ⟨rfl, ⟨2, rfl⟩, fun _ _ => rfl, fun _ _ => rfl, rfl⟩

example :
    let hidden := { shop with visible := fun _ => false }
    Fresh hidden saved ∧ NotNull hidden saved ∧ Referenced hidden saved ∧
      read hidden saved = none := by
  exact ⟨rfl, ⟨2, rfl⟩, fun _ _ => rfl, rfl⟩

end Sigfactory.Association

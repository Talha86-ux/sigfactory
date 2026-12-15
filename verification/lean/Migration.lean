-- Type compatibility of caller reads and writes across a schema and model
-- migration. Models the column types, nullability constraints, and
-- associations that the schema reader and the update contract's keyword sets emit, and proves
-- that the executable compatibility check matches validity in the new schema.

namespace Sigfactory.Migration

inductive ScalarType where
  | integer
  | bigint
  | string
  | text
  | boolean
  deriving DecidableEq, Repr

inductive AssocKind where
  | belongsTo
  | hasOne
  | hasMany
  deriving DecidableEq, Repr

structure Column where
  name : String
  scalar : ScalarType
  required : Bool
  deriving DecidableEq, Repr

structure Association where
  name : String
  kind : AssocKind
  target : String
  foreignKey : String
  keyTable : String
  deriving DecidableEq, Repr

structure ModelSchema where
  owner : String
  table : String
  columns : List Column
  associations : List Association
  deriving DecidableEq, Repr

structure Schema where
  tables : List (String × List Column)
  models : List ModelSchema
  deriving DecidableEq, Repr

-- Caller operations against one model.
-- `readColumn`: reading `record.<col>`. `expectsNonNil = true` represents a
-- caller that dereferences the persisted value without a nil check.
-- `writeColumn`: writing `record.update!(<col>: val)`. `passesNil = true`
-- represents a caller that may pass nil.
-- `readAssociation`: calling `record.<assoc>` expecting `expectedKind` and
-- `expectedTarget`.
inductive Operation where
  | readColumn (model : String) (col : String) (expectsNonNil : Bool)
  | writeColumn (model : String) (col : String) (valueType : ScalarType) (passesNil : Bool)
  | readAssociation (model : String) (assoc : String) (expectedKind : AssocKind) (expectedTarget : String)
  deriving DecidableEq, Repr

inductive Breakage where
  | modelRemoved (model : String)
  | columnRemoved (model : String) (col : String)
  | columnTypeChanged (model : String) (col : String) (was now : ScalarType)
  | columnBecameNullable (model : String) (col : String)
  | columnBecameRequired (model : String) (col : String)
  | associationRemoved (model : String) (assoc : String)
  | foreignKeyRemoved (model : String) (assoc : String) (fk : String)
  | associationKindChanged (model : String) (assoc : String) (was now : AssocKind)
  | associationTargetChanged (model : String) (assoc : String) (was now : String)
  deriving DecidableEq, Repr

def findTable (s : Schema) (table : String) : Option (List Column) :=
  (s.tables.find? (fun p => p.1 == table)).map Prod.snd

def findModel (s : Schema) (owner : String) : Option ModelSchema :=
  s.models.find? (fun m => m.owner == owner)

def findColumn (cols : List Column) (name : String) : Option Column :=
  cols.find? (fun c => c.name == name)

def findAssoc (assocs : List Association) (name : String) : Option Association :=
  assocs.find? (fun a => a.name == name)

def hasColumn (s : Schema) (table col : String) : Bool :=
  match findTable s table with
  | none => false
  | some cols => (findColumn cols col).isSome

def validIn (s : Schema) : Operation → Bool
  | .readColumn model col expectsNonNil =>
      match findModel s model with
      | none => false
      | some m =>
          match findColumn m.columns col with
          | none => false
          | some c => !expectsNonNil || c.required
  | .writeColumn model col valueType passesNil =>
      match findModel s model with
      | none => false
      | some m =>
          match findColumn m.columns col with
          | none => false
          | some c => c.scalar == valueType && (!passesNil || !c.required)
  | .readAssociation model assoc expectedKind expectedTarget =>
      match findModel s model with
      | none => false
      | some m =>
          match findAssoc m.associations assoc with
          | none => false
          | some a =>
              hasColumn s a.keyTable a.foreignKey &&
              a.kind == expectedKind &&
              a.target == expectedTarget

-- Compare one caller operation between `old` and `new` schemas.
-- Assumes `validIn old op = true` when classifying the reason for breakage.
def checkCompatibility (old new : Schema) (op : Operation) : Option Breakage :=
  match op with
  | .readColumn model col expectsNonNil =>
      match findModel new model with
      | none => some (.modelRemoved model)
      | some mNew =>
          match findColumn mNew.columns col with
          | none => some (.columnRemoved model col)
          | some cNew =>
              let typeBreak :=
                match findModel old model with
                | some mOld =>
                    match findColumn mOld.columns col with
                    | some cOld =>
                        if cOld.scalar != cNew.scalar then
                          some (.columnTypeChanged model col cOld.scalar cNew.scalar)
                        else none
                    | none => none
                | none => none
              match typeBreak with
              | some b => some b
              | none =>
                  if expectsNonNil && !cNew.required then
                    some (.columnBecameNullable model col)
                  else none
  | .writeColumn model col valueType passesNil =>
      match findModel new model with
      | none => some (.modelRemoved model)
      | some mNew =>
          match findColumn mNew.columns col with
          | none => some (.columnRemoved model col)
          | some cNew =>
              if cNew.scalar != valueType then
                some (.columnTypeChanged model col valueType cNew.scalar)
              else if passesNil && cNew.required then
                some (.columnBecameRequired model col)
              else none
  | .readAssociation model assoc expectedKind expectedTarget =>
      match findModel new model with
      | none => some (.modelRemoved model)
      | some mNew =>
          match findAssoc mNew.associations assoc with
          | none => some (.associationRemoved model assoc)
          | some aNew =>
              if !hasColumn new aNew.keyTable aNew.foreignKey then
                some (.foreignKeyRemoved model assoc aNew.foreignKey)
              else if aNew.kind != expectedKind then
                some (.associationKindChanged model assoc expectedKind aNew.kind)
              else if aNew.target != expectedTarget then
                some (.associationTargetChanged model assoc expectedTarget aNew.target)
              else none

-- Soundness: if `checkCompatibility` reports no breakage, the operation is
-- valid in the new schema.
theorem compatible_implies_valid (old new : Schema) (op : Operation)
    (h : checkCompatibility old new op = none) : validIn new op = true := by
  cases op with
  | readColumn model col expectsNonNil =>
      simp only [checkCompatibility, validIn] at h ⊢
      cases hm : findModel new model with
      | none => simp [hm] at h
      | some mNew =>
          simp only [hm] at h ⊢
          cases hc : findColumn mNew.columns col with
          | none => simp [hc] at h
          | some cNew =>
              simp only [hc] at h ⊢
              cases expectsNonNil <;> cases hr : cNew.required <;> simp [hr] at h ⊢
              split at h <;> simp_all
  | writeColumn model col valueType passesNil =>
      simp only [checkCompatibility, validIn] at h ⊢
      cases hm : findModel new model with
      | none => simp [hm] at h
      | some mNew =>
          simp only [hm] at h ⊢
          cases hc : findColumn mNew.columns col with
          | none => simp [hc] at h
          | some cNew =>
              simp only [hc] at h ⊢
              by_cases hsc : cNew.scalar = valueType <;>
                cases passesNil <;> cases hr : cNew.required <;> simp [hsc, hr] at h ⊢
  | readAssociation model assoc expectedKind expectedTarget =>
      simp only [checkCompatibility, validIn] at h ⊢
      cases hm : findModel new model with
      | none => simp [hm] at h
      | some mNew =>
          simp only [hm] at h ⊢
          cases ha : findAssoc mNew.associations assoc with
          | none => simp [ha] at h
          | some aNew =>
              simp only [ha] at h ⊢
              cases hfk : hasColumn new aNew.keyTable aNew.foreignKey <;>
                by_cases hk : aNew.kind = expectedKind <;>
                by_cases ht : aNew.target = expectedTarget <;>
                simp [hfk, hk, ht] at h ⊢

-- Completeness for writes and associations: if the operation is valid in the
-- new schema, `checkCompatibility` returns none.
theorem valid_write_implies_compatible (old new : Schema)
    (model col : String) (valueType : ScalarType) (passesNil : Bool)
    (h : validIn new (.writeColumn model col valueType passesNil) = true) :
    checkCompatibility old new (.writeColumn model col valueType passesNil) = none := by
  simp only [validIn, checkCompatibility] at h ⊢
  cases hm : findModel new model with
  | none => simp [hm] at h
  | some mNew =>
      simp only [hm] at h ⊢
      cases hc : findColumn mNew.columns col with
      | none => simp [hc] at h
      | some cNew =>
          simp only [hc] at h ⊢
          by_cases hsc : cNew.scalar = valueType <;>
            cases passesNil <;> cases hr : cNew.required <;> simp [hsc, hr] at h ⊢

theorem valid_assoc_implies_compatible (old new : Schema)
    (model assoc : String) (expectedKind : AssocKind) (expectedTarget : String)
    (h : validIn new (.readAssociation model assoc expectedKind expectedTarget) = true) :
    checkCompatibility old new (.readAssociation model assoc expectedKind expectedTarget) = none := by
  simp only [validIn, checkCompatibility] at h ⊢
  cases hm : findModel new model with
  | none => simp [hm] at h
  | some mNew =>
      simp only [hm] at h ⊢
      cases ha : findAssoc mNew.associations assoc with
      | none => simp [ha] at h
      | some aNew =>
          simp only [ha] at h ⊢
          cases hfk : hasColumn new aNew.keyTable aNew.foreignKey <;>
            by_cases hk : aNew.kind = expectedKind <;>
            by_cases ht : aNew.target = expectedTarget <;>
            simp [hfk, hk, ht] at h ⊢

-- Completeness for reads when the column's scalar type did not change.
theorem valid_read_same_type_implies_compatible (old new : Schema)
    (model col : String) (expectsNonNil : Bool)
    (h : validIn new (.readColumn model col expectsNonNil) = true)
    (hsame : ∀ mOld cOld mNew cNew,
      findModel old model = some mOld →
      findColumn mOld.columns col = some cOld →
      findModel new model = some mNew →
      findColumn mNew.columns col = some cNew →
      cOld.scalar = cNew.scalar) :
    checkCompatibility old new (.readColumn model col expectsNonNil) = none := by
  simp only [validIn, checkCompatibility] at h ⊢
  cases hmNew : findModel new model with
  | none => simp [hmNew] at h
  | some mNew =>
      simp only [hmNew] at h ⊢
      cases hcNew : findColumn mNew.columns col with
      | none => simp [hcNew] at h
      | some cNew =>
          simp only [hcNew] at h ⊢
          have htb : (match findModel old model with
            | some mOld =>
                match findColumn mOld.columns col with
                | some cOld =>
                    if cOld.scalar != cNew.scalar then
                      some (Breakage.columnTypeChanged model col cOld.scalar cNew.scalar)
                    else none
                | none => none
            | none => none) = none := by
            cases hmOld : findModel old model with
            | none => rfl
            | some mOld =>
                cases hcOld : findColumn mOld.columns col with
                | none => simp [hcOld]
                | some cOld =>
                    have heq := hsame mOld cOld mNew cNew hmOld hcOld hmNew hcNew
                    simp [hcOld, heq]
          rw [htb]
          cases expectsNonNil <;> cases hr : cNew.required <;> simp [hr] at h ⊢

-- Tightening null: true -> null: false breaks nullable writes (`passesNil = true`),
-- while preserving non-nil writes of the same scalar type.
theorem tighten_null_breaks_nil_write (old new : Schema) (model col : String)
    (valueType : ScalarType) (mNew : ModelSchema) (cNew : Column)
    (hm : findModel new model = some mNew)
    (hc : findColumn mNew.columns col = some cNew)
    (hsc : cNew.scalar = valueType)
    (hreq : cNew.required = true) :
    checkCompatibility old new (.writeColumn model col valueType true) =
      some (.columnBecameRequired model col) := by
  simp [checkCompatibility, hm, hc, hsc, hreq]

theorem tighten_null_preserves_nonnil_write (old new : Schema) (model col : String)
    (valueType : ScalarType) (mNew : ModelSchema) (cNew : Column)
    (hm : findModel new model = some mNew)
    (hc : findColumn mNew.columns col = some cNew)
    (hsc : cNew.scalar = valueType) :
    checkCompatibility old new (.writeColumn model col valueType false) = none := by
  simp [checkCompatibility, hm, hc, hsc]

-- Relaxing null: false -> null: true preserves all writes of the same type
-- (including nullable writes), while breaking non-nil reads.
theorem relax_null_preserves_write (old new : Schema) (model col : String)
    (valueType : ScalarType) (passesNil : Bool) (mNew : ModelSchema) (cNew : Column)
    (hm : findModel new model = some mNew)
    (hc : findColumn mNew.columns col = some cNew)
    (hsc : cNew.scalar = valueType)
    (hopt : cNew.required = false) :
    checkCompatibility old new (.writeColumn model col valueType passesNil) = none := by
  cases passesNil <;> simp [checkCompatibility, hm, hc, hsc, hopt]

theorem relax_null_breaks_nonnil_read (old new : Schema) (model col : String)
    (mOld mNew : ModelSchema) (cOld cNew : Column)
    (hmOld : findModel old model = some mOld)
    (hcOld : findColumn mOld.columns col = some cOld)
    (hmNew : findModel new model = some mNew)
    (hcNew : findColumn mNew.columns col = some cNew)
    (hsc : cOld.scalar = cNew.scalar)
    (hopt : cNew.required = false) :
    checkCompatibility old new (.readColumn model col true) =
      some (.columnBecameNullable model col) := by
  simp [checkCompatibility, hmOld, hcOld, hmNew, hcNew, hsc, hopt]

-- Dropping a column breaks both reads and writes of that column.
theorem drop_column_breaks_read (old new : Schema) (model col : String) (expectsNonNil : Bool)
    (mNew : ModelSchema)
    (hm : findModel new model = some mNew)
    (hc : findColumn mNew.columns col = none) :
    checkCompatibility old new (.readColumn model col expectsNonNil) =
      some (.columnRemoved model col) := by
  simp [checkCompatibility, hm, hc]

theorem drop_column_breaks_write (old new : Schema) (model col : String)
    (valueType : ScalarType) (passesNil : Bool) (mNew : ModelSchema)
    (hm : findModel new model = some mNew)
    (hc : findColumn mNew.columns col = none) :
    checkCompatibility old new (.writeColumn model col valueType passesNil) =
      some (.columnRemoved model col) := by
  simp [checkCompatibility, hm, hc]

-- Dropping the foreign key column breaks an association that depends on it.
theorem drop_fk_breaks_association (old new : Schema) (model assoc : String)
    (expectedKind : AssocKind) (expectedTarget : String)
    (mNew : ModelSchema) (aNew : Association)
    (hm : findModel new model = some mNew)
    (ha : findAssoc mNew.associations assoc = some aNew)
    (hfk : hasColumn new aNew.keyTable aNew.foreignKey = false) :
    checkCompatibility old new (.readAssociation model assoc expectedKind expectedTarget) =
      some (.foreignKeyRemoved model assoc aNew.foreignKey) := by
  simp [checkCompatibility, hm, ha, hfk]

-- Changing an association's kind or target breaks callers expecting the old one.
theorem change_assoc_kind_breaks (old new : Schema) (model assoc : String)
    (expectedKind : AssocKind) (expectedTarget : String)
    (mNew : ModelSchema) (aNew : Association)
    (hm : findModel new model = some mNew)
    (ha : findAssoc mNew.associations assoc = some aNew)
    (hfk : hasColumn new aNew.keyTable aNew.foreignKey = true)
    (hk : aNew.kind ≠ expectedKind) :
    checkCompatibility old new (.readAssociation model assoc expectedKind expectedTarget) =
      some (.associationKindChanged model assoc expectedKind aNew.kind) := by
  have hne : (aNew.kind != expectedKind) = true := by
    simp [bne_iff_ne, hk]
  simp [checkCompatibility, hm, ha, hfk, hne]

theorem change_assoc_target_breaks (old new : Schema) (model assoc : String)
    (expectedKind : AssocKind) (expectedTarget : String)
    (mNew : ModelSchema) (aNew : Association)
    (hm : findModel new model = some mNew)
    (ha : findAssoc mNew.associations assoc = some aNew)
    (hfk : hasColumn new aNew.keyTable aNew.foreignKey = true)
    (hk : aNew.kind = expectedKind)
    (ht : aNew.target ≠ expectedTarget) :
    checkCompatibility old new (.readAssociation model assoc expectedKind expectedTarget) =
      some (.associationTargetChanged model assoc expectedTarget aNew.target) := by
  have hne : (aNew.target != expectedTarget) = true := by
    simp [bne_iff_ne, ht]
  simp [checkCompatibility, hm, ha, hfk, hk, hne]

end Sigfactory.Migration

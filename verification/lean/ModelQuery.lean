import Std

namespace Sigfactory.ModelQuery

structure Relation where
  model : String
  predicates : List String
  deriving DecidableEq

def whereFields (relation : Relation) (keys : List String) : Relation :=
  { relation with predicates := relation.predicates ++ keys }

theorem where_keeps_model (relation : Relation) (keys : List String) :
    (whereFields relation keys).model = relation.model := rfl

/-- `where("sql", *binds)` adds a fragment Lean does not read; the result is
still the model's relation. -/
def whereText (relation : Relation) (sql : String) : Relation :=
  { relation with predicates := relation.predicates ++ [sql] }

theorem where_text_keeps_model (relation : Relation) (sql : String) :
    (whereText relation sql).model = relation.model := rfl

/-- A where value is cast into the predicate. The search result is still
the model's relation, whether the value is one element, a list, a range,
or the records of an association. -/
inductive WhereValue where
  | one
  | list
  | range
  | records

def searched (model : String) (_value : WhereValue) : String := model

theorem where_value_is_not_the_rows (model : String) (value : WhereValue) :
    searched model value = model := rfl

inductive Arguments where
  | one
  | many (size : Nat)

inductive Result where
  | record (model : String)
  | array (models : List String)
  deriving DecidableEq

def constructed (model : String) : Arguments → Result
  | .one => .record model
  | .many size => .array (List.replicate size model)

theorem expected_batch_models (model : String) (size : Nat) :
    constructed model (.many size) = .array (List.replicate size model) := rfl

theorem create_retains_record_type_on_rollback (model : String) :
    constructed model .one = .record model := rfl

/-- `Model.new` assigns the hash `create!` takes, one record at a time:
an array is not a hash, and Active Model's assignment raises on it. -/
def build (model : String) : Arguments → Option Result
  | .one => some (.record model)
  | .many _ => none

theorem build_matches_single_create (model : String) :
    build model .one = some (constructed model .one) := rfl

theorem build_refuses_batches (model : String) (size : Nat) :
    build model (.many size) = none := rfl

/-- Active Model assigns a hash by calling each key's writer in turn
(`public_send("#{key}=", value)`), so a writer takes what the hash field
takes. -/
def assign {σ α : Type} (write : σ → String → α → σ) (record : σ) (attributes : List (String × α)) : σ :=
  attributes.foldl (fun current pair => write current pair.1 pair.2) record

theorem assign_one {σ α : Type} (write : σ → String → α → σ) (record : σ) (key : String) (value : α) :
    assign write record [(key, value)] = write record key value := rfl

theorem assign_append {σ α : Type} (write : σ → String → α → σ) (record : σ) (first rest : List (String × α)) :
    assign write record (first ++ rest) = assign write (assign write record first) rest := by
  simp [assign, List.foldl_append]

structure StoredRecord where
  model : String
  persisted : Bool
  deriving DecidableEq

def destroyModel (accepted : Bool) (record : StoredRecord) : StoredRecord :=
  if accepted then { record with persisted := false } else record

theorem rejected_destroy_returns_a_persisted_record (model : String) :
    (destroyModel false ⟨model, true⟩).persisted = true := rfl

structure AssociationRow where
  owner : String
  model : String

def firstRelated (owner : String) (ordered : List AssociationRow) : Option AssociationRow :=
  ordered.find? (fun row => row.owner == owner)

theorem first_related_empty (owner : String) : firstRelated owner [] = none := rfl

theorem first_related_preserves_owner_and_model (owner target : String) (ordered : List AssociationRow)
    (typed : ∀ row ∈ ordered, row.model = target) (row : AssociationRow)
    (found : firstRelated owner ordered = some row) : row.owner = owner ∧ row.model = target := by
  unfold firstRelated at found
  have ownership : (row.owner == owner) = true :=
    List.find?_some (p := fun (candidate : AssociationRow) => candidate.owner == owner) found
  exact ⟨beq_iff_eq.mp ownership, typed row (List.mem_of_find?_eq_some found)⟩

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

structure PolymorphicRow where
  tag : String
  key : Nat
  deriving DecidableEq

def polymorphicRows (tag : String) (encodedKey : Option Nat) (rows : List PolymorphicRow) :
    List PolymorphicRow :=
  match encodedKey with
  | none => []
  | some key => rows.filter (fun row => row.tag == tag && row.key == key)

theorem polymorphic_row_preserves_tag_and_key (tag : String) (key : Nat)
    (rows : List PolymorphicRow) (row : PolymorphicRow)
    (selected : row ∈ polymorphicRows tag (some key) rows) : row.tag = tag ∧ row.key = key := by
  simp only [polymorphicRows, List.mem_filter] at selected
  simpa using selected.2

theorem missing_encoded_key_matches_no_row (tag : String) (rows : List PolymorphicRow) :
    polymorphicRows tag none rows = [] := rfl

inductive DelegationDispatch where
  | existing
  | forwarded
  | absentNil
  | absentError
  | missingMethod
  deriving DecidableEq

def delegateMissing (existing targetPresent targetPublic allowNil : Bool) : DelegationDispatch :=
  if existing then .existing
  else if targetPresent then
    if targetPublic then .forwarded else .missingMethod
  else if allowNil then .absentNil else .absentError

theorem delegation_preserves_existing (present visible allowNil : Bool) :
    delegateMissing true present visible allowNil = .existing := rfl

theorem delegation_forwards_public (allowNil : Bool) :
    delegateMissing false true true allowNil = .forwarded := rfl

theorem delegation_preserves_nil_policy (allowNil : Bool) :
    delegateMissing false false false allowNil = if allowNil then .absentNil else .absentError := rfl

def resolveAlias (name column supplied : String) : String :=
  if supplied == name then column else supplied

theorem alias_reads_column {α : Type} (name column : String) (read : String → Option α) :
    read (resolveAlias name column name) = read column := by
  simp [resolveAlias]

def writeAlias {α : Type} (name column : String) (value : Option α) (row : String → Option α) :
    String → Option α :=
  fun key => if key == resolveAlias name column name then value else row key

theorem alias_writes_column {α : Type} (name column : String) (value : Option α)
    (row : String → Option α) : writeAlias name column value row column = value := by
  simp [writeAlias, resolveAlias]

structure NestedChild where
  owner : Nat
  id : Nat

def findNestedChild (owner id : Nat) (children : List NestedChild) : Option NestedChild :=
  children.find? (fun child => child.owner == owner && child.id == id)

theorem nested_edit_retains_owner (owner id : Nat) (children : List NestedChild)
    (child : NestedChild) (found : findNestedChild owner id children = some child) :
    child.owner = owner ∧ child.id = id := by
  unfold findNestedChild at found
  have linked : (child.owner == owner && child.id == id) = true :=
    List.find?_some (p := fun (candidate : NestedChild) => candidate.owner == owner && candidate.id == id) found
  simpa using linked

def registerPrimary (current : Option String) (candidate : String) : Except String String :=
  match current with
  | none => .ok candidate
  | some existing => if existing = candidate then .ok candidate else .error existing

theorem primary_registration_returns_receiver (current : Option String) (candidate result : String)
    (successful : registerPrimary current candidate = .ok result) : result = candidate := by
  cases current with
  | none => simpa [registerPrimary, eq_comm] using successful
  | some existing =>
    by_cases same : existing = candidate
    · simpa [registerPrimary, same, eq_comm] using successful
    · simp [registerPrimary, same] at successful

theorem primary_registration_preserves_conflict (existing candidate : String) (different : existing ≠ candidate) :
    registerPrimary (some existing) candidate = .error existing := by
  simp [registerPrimary, different]

inductive RowIteration (α : Type) where
  | block (yielded returned : List α)
  | enumerator (records : List α)

def iterateRows {α : Type} (records : List α) (withBlock : Bool) : RowIteration α :=
  if withBlock then .block records records else .enumerator records

theorem row_iteration_yields_and_returns_records {α : Type} (records : List α) :
    iterateRows records true = .block records records := rfl

theorem deferred_iteration_retains_records {α : Type} (records : List α) :
    iterateRows records false = .enumerator records := rfl

inductive DecodedDateTime where
  | plain (epoch : Int)
  | zoned (epoch : Int)

def decodeDateTime (stored : Option Int) (zoned : Bool) : Option DecodedDateTime :=
  stored.map (if zoned then .zoned else .plain)

def epochSeconds : DecodedDateTime → Int
  | .plain epoch | .zoned epoch => epoch

theorem datetime_retains_epoch (stored : Option Int) (zoned : Bool) :
    (decodeDateTime stored zoned).map epochSeconds = stored := by
  cases stored <;> cases zoned <;> rfl

-- Postgres keeps infinity and -infinity in a timestamp column, and its type
-- reads them as Float before the Rails codec sees a time.
inductive StoredTimestamp where
  | finite (epoch : Int)
  | infinity
  | negativeInfinity

inductive PostgresDateTime where
  | time (decoded : DecodedDateTime)
  | float (positive : Bool)

def decodePostgresDateTime (stored : Option StoredTimestamp) (zoned : Bool) : Option PostgresDateTime :=
  stored.map fun
    | .finite epoch => .time (if zoned then .zoned epoch else .plain epoch)
    | .infinity => .float true
    | .negativeInfinity => .float false

theorem postgres_finite_datetime_is_rails_datetime (stored : Option Int) (zoned : Bool) :
    decodePostgresDateTime (stored.map .finite) zoned = (decodeDateTime stored zoned).map .time := by
  cases stored <;> cases zoned <;> rfl

theorem postgres_infinity_is_float (zoned : Bool) :
    decodePostgresDateTime (some .infinity) zoned = some (.float true) := rfl

theorem postgres_negative_infinity_is_float (zoned : Bool) :
    decodePostgresDateTime (some .negativeInfinity) zoned = some (.float false) := rfl

inductive ValidationIssue where
  | blank | tooLong | invalid | taken
  deriving DecidableEq

def validationIssues (present : Bool) (length maximum : Nat) (formatMatches taken : Bool) : List ValidationIssue :=
  (if present then [] else [.blank]) ++ (if length > maximum then [.tooLong] else []) ++
  (if formatMatches then [] else [.invalid]) ++ (if taken then [.taken] else [])

theorem excessive_length_is_reported (length maximum : Nat) (excess : length > maximum) :
    .tooLong ∈ validationIssues true length maximum true false := by
  simp [validationIssues, excess]

def factoryResult {α : Type} (created : Option α) (associationCompleted : Bool) : Option α :=
  if associationCompleted then created else none

theorem factory_keeps_created_record {α : Type} (record : α) :
    factoryResult (some record) true = some record := rfl

theorem failed_association_has_no_factory_result {α : Type} (record : α) :
    factoryResult (some record) false = none := rfl

inductive StringBuild where
  | literal
  | alphabet (count : Nat)
  | mapped (count : Nat) (body : StringBuild)
  | sample (input : StringBuild)
  | join (input : StringBuild)

inductive StringShape where
  | string
  | array (count : Nat)
  deriving DecidableEq

def inferStringBuild : StringBuild → Option StringShape
  | .literal => some .string
  | .alphabet count => some (.array count)
  | .mapped count body =>
    match inferStringBuild body with
    | some .string => some (.array count)
    | _ => none
  | .sample input =>
    match inferStringBuild input with
    | some (.array (Nat.succ _)) => some .string
    | _ => none
  | .join input =>
    match inferStringBuild input with
    | some (.array _) => some .string
    | _ => none

theorem empty_sample_has_no_string_claim : inferStringBuild (.sample (.alphabet 0)) = none := rfl

theorem joining_empty_letters_returns_string : inferStringBuild (.join (.alphabet 0)) = some .string := rfl

inductive LastResult (α : Type) where
  | single (record : Option α)
  | many (records : List α)
  deriving DecidableEq

def selectLast {α : Type} (rows : List α) (limit : Option Nat) : LastResult α :=
  match limit with
  | none => .single rows.getLast?
  | some n => .many (rows.drop (rows.length - n))

/-- What `Arel.sql` is handed: a plain String, or a literal it made before. -/
inductive SqlText where
  | text (sql : String)
  | literal (sql : String)
  deriving DecidableEq

inductive SqlNode where
  | literal (sql : String)
  | bound (sql : String) (binds : Nat)
  deriving DecidableEq

/-- `Arel.sql(sql, *binds)`: a literal stays as it is, a String with no
binds becomes a literal, and binds make a bound literal. -/
def arelSql : SqlText → Nat → SqlNode
  | .literal sql, _ => .literal sql
  | .text sql, 0 => .literal sql
  | .text sql, binds + 1 => .bound sql (binds + 1)

theorem plain_sql_is_literal (sql : String) : arelSql (.text sql) 0 = .literal sql := rfl

theorem literal_sql_is_kept (sql : String) (binds : Nat) : arelSql (.literal sql) binds = .literal sql := by
  cases binds <;> rfl

theorem bound_sql_is_not_literal (sql : String) (binds : Nat) (more : 0 < binds) (other : String) :
    arelSql (.text sql) binds ≠ .literal other := by
  cases binds with
  | zero => cases more
  | succ n => simp [arelSql]

theorem last_on_empty {α : Type} : selectLast ([] : List α) none = .single none := rfl

theorem last_count_retains_row_type {α : Type} (rows : List α) (count : Nat) :
    selectLast rows (some count) = .many (rows.drop (rows.length - count)) := rfl

end Sigfactory.ModelQuery

-- The model of the conditions a model's query takes. Each key of the
-- query record is a typed column, a typed belongs_to, or a loose key whose
-- value stays untyped, and the rule gives each the values Active Record
-- reads for it: the type and a list of it, then a Set and a range for one
-- class or nil, a record for an integer id, a String and a list of them
-- for an id that a contract says takes one, and a range of times for a
-- datetime. The table's own key holds the same record again. The create
-- record holds each key of the model's writes, none required. The
-- checkers hold the written records and overloads to the rule.
namespace Sigfactory.QueryConditions

inductive Kind where
  | column
  | association
  | loose
  deriving DecidableEq

/-- One key of the query record, with what its type says: one class or
nil (`simple`), the integer id (`integer`), or a datetime (`time`); and
whether a contract said that the key takes a String too (`strings`). -/
structure Key where
  name : String
  kind : Kind
  simple : Bool
  integer : Bool
  time : Bool
  strings : Bool
  deriving DecidableEq

/-- One alternative of a written value. -/
inductive Arm where
  | listed
  | set
  | range
  | record
  | string
  | strings
  | timeRange
  | subquery
  | untyped
  | other
  deriving DecidableEq

/-- The values the rule gives one key. -/
def arms (key : Key) : List Arm :=
  match key.kind with
  | .loose => [.untyped]
  | .association => if key.simple then [.listed, .set] else [.listed]
  | .column =>
    if key.time then [.listed, .timeRange]
    else if key.simple then
      [.listed, .set, .range] ++ (if key.integer then [.record] else []) ++ (if key.strings then [.string, .strings] else [])
    else [.listed]

/-- The values of a key, with the relation every typed key takes where a
contract named one. -/
def armsWith (relation : Bool) (key : Key) : List Arm :=
  arms key ++ (if relation && key.kind != .loose then [.subquery] else [])

def fieldsOf (relation : Bool) (keys : List Key) : List (String × List Arm) :=
  keys.map (fun key => (key.name, armsWith relation key))

/-- The written query record: its fields, the table key's record apart,
and how many of its fields are required. -/
structure Query where
  fields : List (String × List Arm)
  table : Option (String × List (String × List Arm))
  required : Nat
  deriving DecidableEq

/-- The record holds each key, in order, with the values the rule gives
it, and under the table's key the same fields again; none is required. -/
def queryWritten (keys : List Key) (table : Option String) (relation : Bool) (written : Query) : Bool :=
  decide (written = { fields := fieldsOf relation keys, table := table.map (fun name => (name, fieldsOf relation keys)), required := 0 })

/-- The create record holds each key of the writes with its type, and
none is required. -/
def createWritten (expected written : List (String × String)) (required : Nat) : Bool :=
  required == 0 && decide (written = expected)

inductive Method where
  | where
  | create
  | negation (tables : List (String × String))
  | emptyScope
  | duplicate
  | combine
  | requiredFinder
  | first
  | findSigned
  | destroyAll
  deriving DecidableEq

/-- One written overload, by the form it has. -/
inductive Overload where
  | query
  | chain
  | fragment
  | tables
  | joined (table : String × String)
  | emptyRelation
  | copy
  | createOne
  | createMany
  | relation
  | record
  | records
  | optional
  | limited
  | signed
  | other
  deriving DecidableEq

def overloads : Method → List Overload
  | .where => [.query, .chain, .fragment, .tables]
  | .create => [.createOne, .createMany]
  | .negation tables => [.query, .fragment] ++ tables.map Overload.joined
  | .emptyScope => [.emptyRelation]
  | .duplicate => [.copy]
  | .combine => [.relation]
  | .requiredFinder => [.record]
  | .first => [.optional, .limited]
  | .findSigned => [.signed]
  | .destroyAll => [.records]

/-- The method has each overload of its rule, once, and no other. -/
def methodWritten (method : Method) (written : List Overload) : Bool :=
  written.length == (overloads method).length && (overloads method).all written.contains &&
    written.all (overloads method).contains

theorem a_loose_key_takes_anything (key : Key) (loose : key.kind = .loose) : arms key = [.untyped] := by
  simp [arms, loose]

theorem an_association_takes_no_record (key : Key) (association : key.kind = .association) :
    (arms key).contains .record = false := by
  cases h : key.simple <;> simp [arms, association, h]

theorem an_overload_left_out_is_refused (method : Method) (written : List Overload) (overload : Overload)
    (expected : (overloads method).contains overload = true) (missing : written.contains overload = false) :
    methodWritten method written = false := by
  simp only [methodWritten, Bool.and_eq_false_iff]
  left; right
  simp only [List.all_eq_false]
  exact ⟨overload, by simpa using expected, by simpa using missing⟩

end Sigfactory.QueryConditions

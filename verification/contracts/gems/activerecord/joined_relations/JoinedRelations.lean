import Std

-- The model of joins and includes by association name. joins,
-- left_joins, and left_outer_joins take the resolved associations, then
-- the others, a Hash of nested ones, several at once, and SQL. An inner
-- join keeps the model's query; a left join on a resolved association
-- gives the relation after a left join, and on any other form it answers
-- untyped. includes takes the declared associations, then several of all
-- of them, and keeps the query. The checkers hold the written overloads
-- to those lists, in the order the rule writes them.
namespace Sigfactory.JoinedRelations

/-- The arguments of one written overload. -/
inductive Form where
  | names (names : List String)
  | nested (names : List String)
  | several (names : List String)
  | preload (names : List String)
  | sql
  | other
  deriving DecidableEq

/-- What one written overload returns. -/
inductive Returns where
  | query
  | left
  | loose
  | other
  deriving DecidableEq

/-- The names once each, in the order they first come. -/
def once (names : List String) : List String :=
  names.foldl (fun kept name => if kept.contains name then kept else kept ++ [name]) []

/-- The overloads the rule writes for one join method. -/
def joins (names others : List String) (inner left : Bool) : List (Form × Returns) :=
  let all := once (names ++ others)
  let untypedJoin := if inner then Returns.query else Returns.loose
  [(Form.names names, if inner || !left then Returns.query else Returns.left)] ++
    (if others.isEmpty then [] else [(Form.names (once others), untypedJoin)]) ++
    [(Form.nested all, untypedJoin), (Form.several all, untypedJoin), (Form.sql, Returns.query)]

def joinsWritten (names others : List String) (inner left : Bool) (written : List (Form × Returns)) : Bool :=
  decide (written = joins names others inner left)

/-- The overloads the rule writes for includes. -/
def includes (associations others : List String) : List (Form × Returns) :=
  [(Form.names associations, Returns.query), (Form.preload (once (associations ++ others)), Returns.query)]

def includesWritten (associations others : List String) (written : List (Form × Returns)) : Bool :=
  decide (written = includes associations others)

/-- An inner join by name keeps the model's query. -/
theorem an_inner_join_keeps_the_query (names others : List String) (left : Bool) :
    (Form.names names, Returns.query) ∈ joins names others true left := by
  simp [joins]

/-- A left join gives the relation after a left join only where the
model has a resolved association with the other table's id. -/
theorem a_left_join_gives_the_left_relation (names others : List String) :
    (Form.names names, Returns.left) ∈ joins names others false true := by
  simp [joins]

/-- SQL always keeps the model's query. -/
theorem sql_keeps_the_query (names others : List String) (inner left : Bool) :
    (Form.sql, Returns.query) ∈ joins names others inner left := by
  simp [joins]

/-- includes keeps the model's query in every form. -/
theorem includes_keeps_the_query (associations others : List String) (form : Form) (returns : Returns)
    (h : (form, returns) ∈ includes associations others) : returns = Returns.query := by
  simp [includes] at h
  rcases h with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> rfl


-- What a joined row gives: one base row and at most one matching target.
-- A returned SQL NULL differs from an absent result row and from a later
-- association miss, so a column of a left-joined table reads nil.
section Rows

def emits (outer matched : Bool) : Bool := outer || matched

def isNull (target matched dataNull : Bool) : Bool :=
  dataNull || (target && !matched)

def nullable (outer target intrinsic : Bool) : Bool :=
  intrinsic || (outer && target)

-- A column's own nullability and the join are the only constraints in
-- this model. Extra predicates can remove witnesses in a real database.
def possible (outer target intrinsic : Bool) : Prop :=
  ∃ matched dataNull : Bool, emits outer matched = true ∧
    (dataNull = true → intrinsic = true) ∧ isNull target matched dataNull = true

theorem exactNull (outer target intrinsic : Bool) :
    nullable outer target intrinsic = true ↔ possible outer target intrinsic := by
  unfold possible
  cases outer <;> cases target <;> cases intrinsic <;> decide

def lookup (cached : Option Bool) (current : Bool) : Bool :=
  cached.getD current

theorem innerMatched {matched : Bool} (h : emits false matched = true) :
    matched = true := by simpa [emits] using h

theorem stable (matched : Bool) (h : emits false matched = true) :
    lookup none matched = true := innerMatched h

-- A cached positive can outlive a deletion. A fresh lookup can fail
-- despite an earlier inner match. Assume no reassignment or stale key.
theorem deleted (cached : Bool) :
    lookup (if cached then some true else none) false = cached := by
  cases cached <;> rfl

example : emits false true = true ∧ lookup none false = false := by decide

end Rows

end Sigfactory.JoinedRelations

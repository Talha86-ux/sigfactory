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

end Sigfactory.JoinedRelations

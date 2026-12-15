import Names

-- The model of joins and includes by association name. joins,
-- left_joins, and left_outer_joins take the resolved associations, then
-- the others, a Hash of nested ones, several at once, and SQL. An inner
-- join keeps the model's query; a left join on a resolved association
-- gives the relation after a left join, and on any other form it answers
-- untyped. includes takes the declared associations, then several of all
-- of them, and keeps the query. The checkers hold the written overloads
-- to those lists, in the order the rule writes them.
namespace Sigfactory.JoinedRelations

open Sigfactory.Names

/-- The arguments of one written overload, over names or their numbers. -/
inductive Form (α : Type) where
  | names (names : List α)
  | nested (names : List α)
  | several (names : List α)
  | preload (names : List α)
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
def once [BEq α] (names : List α) : List α :=
  names.foldl (fun kept name => if kept.contains name then kept else kept ++ [name]) []

/-- The overloads the rule writes for one join method. -/
def joins [BEq α] (names others : List α) (inner left : Bool) : List (Form α × Returns) :=
  let all := once (names ++ others)
  let untypedJoin := if inner then Returns.query else Returns.loose
  [(Form.names names, if inner || !left then Returns.query else Returns.left)] ++
    (if others.isEmpty then [] else [(Form.names (once others), untypedJoin)]) ++
    [(Form.nested all, untypedJoin), (Form.several all, untypedJoin), (Form.sql, Returns.query)]

def joinsWritten [BEq α] [DecidableEq α] (names others : List α) (inner left : Bool) (written : List (Form α × Returns)) : Bool :=
  decide (written = joins names others inner left)

/-- The overloads the rule writes for includes. -/
def includes [BEq α] (associations others : List α) : List (Form α × Returns) :=
  [(Form.names associations, Returns.query), (Form.preload (once (associations ++ others)), Returns.query)]

def includesWritten [BEq α] [DecidableEq α] (associations others : List α) (written : List (Form α × Returns)) : Bool :=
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
theorem includes_keeps_the_query (associations others : List String) (form : Form String) (returns : Returns)
    (h : (form, returns) ∈ includes associations others) : returns = Returns.query := by
  simp [includes] at h
  rcases h with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> rfl

/-! The checkers over 60 names put each name through `once`, which looks it
up among the names before it, and compare the lists they make with the
written ones: thousands of string comparisons, which the kernel makes
byte by byte. A certificate proves `joinsWritten` and `includesWritten`
by deciding them over the numbers of the names, which decides the same
(`joinsWritten_keyed`, `includesWritten_keyed`). -/

/-- The form with each name put through `f`. -/
def Form.map (f : α → β) : Form α → Form β
  | .names ns => .names (ns.map f)
  | .nested ns => .nested (ns.map f)
  | .several ns => .several (ns.map f)
  | .preload ns => .preload (ns.map f)
  | .sql => .sql
  | .other => .other

/-- One overload with each name put through `f`. -/
def entryMap (f : α → β) (entry : Form α × Returns) : Form β × Returns := (entry.1.map f, entry.2)

theorem entryMap_inj {f : α → β} (inj : ∀ a b, f a = f b → a = b) :
    Function.Injective (entryMap f) := by
  intro (form₁, returns₁) (form₂, returns₂) h
  simp only [entryMap, Prod.mk.injEq] at h
  obtain ⟨h, rfl⟩ := h
  cases form₁ <;> cases form₂ <;> simp_all [Form.map] <;> exact map_inj inj h

theorem once_map [BEq α] [LawfulBEq α] [BEq β] [LawfulBEq β] {f : α → β}
    (inj : ∀ a b, f a = f b → a = b) (names : List α) :
    once (names.map f) = (once names).map f := by
  suffices h : ∀ kept : List α,
      (names.map f).foldl (fun kept name => if kept.contains name then kept else kept ++ [name]) (kept.map f) =
        (names.foldl (fun kept name => if kept.contains name then kept else kept ++ [name]) kept).map f by
    simpa [once] using h []
  induction names with
  | nil => intro kept; rfl
  | cons name rest ih =>
    intro kept
    simp only [List.map_cons, List.foldl_cons, contains_map_inj inj]
    by_cases h : kept.contains name = true
    · simp only [h, ite_true]; exact ih kept
    · simp only [h]; simpa using ih (kept ++ [name])

theorem joins_map [BEq α] [LawfulBEq α] [BEq β] [LawfulBEq β] {f : α → β}
    (inj : ∀ a b, f a = f b → a = b) (names others : List α) (inner left : Bool) :
    joins (names.map f) (others.map f) inner left = (joins names others inner left).map (entryMap f) := by
  simp only [joins, ← List.map_append, once_map inj, List.isEmpty_map]
  split <;> split <;> simp [entryMap, Form.map]

theorem includes_map [BEq α] [LawfulBEq α] [BEq β] [LawfulBEq β] {f : α → β}
    (inj : ∀ a b, f a = f b → a = b) (associations others : List α) :
    includes (associations.map f) (others.map f) = (includes associations others).map (entryMap f) := by
  simp [includes, ← List.map_append, once_map inj, entryMap, Form.map]

theorem joinsWritten_keyed (names others : List String) (inner left : Bool) (written : List (Form String × Returns)) :
    joinsWritten (names.map key) (others.map key) inner left (written.map (entryMap key)) =
      joinsWritten names others inner left written := by
  simp only [joinsWritten, joins_map (fun _ _ h => key_inj h), decide_eq_decide]
  exact ⟨fun h => map_inj (fun _ _ e => entryMap_inj (fun _ _ e => key_inj e) e) h, fun h => h ▸ rfl⟩

theorem includesWritten_keyed (associations others : List String) (written : List (Form String × Returns)) :
    includesWritten (associations.map key) (others.map key) (written.map (entryMap key)) =
      includesWritten associations others written := by
  simp only [includesWritten, includes_map (fun _ _ h => key_inj h), decide_eq_decide]
  exact ⟨fun h => map_inj (fun _ _ e => entryMap_inj (fun _ _ e => key_inj e) e) h, fun h => h ▸ rfl⟩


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

example : emits false true = true ∧ lookup none false = false := by decide

end Rows

end Sigfactory.JoinedRelations

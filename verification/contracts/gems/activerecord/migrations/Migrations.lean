/- A migration and a schema file, for every application.

   A migration answers a name it does not define in `method_missing`,
   which sends it, through the execution strategy (and in Rails 8.2 the
   compatibility behavior), to the connection when the strategy responds
   to it; Rails's own strategy sends it to the connection. `create_table`
   in `Current` yields `compatible_table_definition(t)` of what the
   connection's `create_table` yields, the adapter's TableDefinition, and
   `compatible_table_definition` gives `t` with modules prepended to its
   singleton class, which leaves its class as it is. `change_table`
   yields the adapter's Table, from the connection or, while a change is
   reverted, from the recorder's delegate. `Schema[version]` is a class
   under the Compatibility class of the version, and its `define` runs
   the block on a new instance of it.

   So a statement a migration does not define is the connection's
   (`a_statement_goes_to_the_connection`), the block of create_table gets
   the adapter's TableDefinition in every version
   (`create_table_yields_the_definition`), the block of change_table gets
   its Table, reverted or not (`change_table_yields_the_table`), and the
   self of define is a Migration::Current
   (`define_runs_on_a_current`). Ruby decodes the observations of one
   run. -/
namespace Sigfactory.Migrations

section
variable {N R : Type}

/-- `method_missing`: what the strategy answers, which is the
    connection's method, when it responds to the name; else `super`,
    which raises (none). -/
def methodMissing (responds : N → Bool) (connection : N → R) (name : N) : Option R :=
  if responds name then some (connection name) else none

theorem a_statement_goes_to_the_connection (responds : N → Bool) (connection : N → R) (name : N) (result : R)
    (h : methodMissing responds connection name = some result) : result = connection name := by
  unfold methodMissing at h
  split at h
  · cases h; rfl
  · cases h

end

section
variable {A C M : Type}

/-- An object as the contract reads it: its class, and the modules
    prepended to its singleton class. -/
structure Obj (C M : Type) where
  cls : C
  prepended : List M

/-- `compatible_table_definition` of one Compatibility version:
    `t.singleton_class.prepend(TableDefinition)`, then `super`, ending
    with `t` itself. -/
def compatible (modules : List M) (t : Obj C M) : Obj C M :=
  { t with prepended := modules ++ t.prepended }

/-- What the block of `create_table` gets, for an adapter whose
    `create_table_definition` makes an object of `definition adapter`,
    in a migration whose versions prepend `modules`. -/
def createYield (definition : A → C) (adapter : A) (modules : List M) : Obj C M :=
  compatible modules ⟨definition adapter, []⟩

/-- What the block of `change_table` gets: the adapter's Table, from the
    connection or, while a change is reverted, from the recorder's
    delegate, which is the same connection. -/
def changeYield (table : A → C) (adapter : A) (modules : List M) (_reverted : Bool) : Obj C M :=
  compatible modules ⟨table adapter, []⟩

theorem create_table_yields_the_definition (definition : A → C) (adapter : A) (modules : List M) :
    (createYield definition adapter modules).cls = definition adapter := rfl

theorem change_table_yields_the_table (table : A → C) (adapter : A) (modules : List M) (reverted : Bool) :
    (changeYield table adapter modules reverted).cls = table adapter := rfl

/-- `Schema[version]` is a subclass of the Compatibility class of the
    version, and every Compatibility class is a Migration::Current, so
    the instance `define` runs the block on is one. -/
theorem define_runs_on_a_current (isA : C → C → Prop) (trans : ∀ a b c, isA a b → isA b c → isA a c)
    (schema compatibility current : C) (sub : isA schema compatibility) (compat : isA compatibility current) :
    isA schema current := trans _ _ _ sub compat

end

/-- The conformance's adapter, SQLite: its TableDefinition, and the
    Table it uses, which is Active Record's own. -/
def definition (_adapter : Unit) : String := "ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition"
def table (_adapter : Unit) : String := "ActiveRecord::ConnectionAdapters::Table"

/-- What the conformance saw: the class of what create_table and
    change_table yielded, in a migration of this version, of an old one,
    and reverted, is what the model gives; a statement the migration did
    not define was answered by the connection of its adapter; and the
    self of define was a Current, the class extended Definition's
    ClassMethods, and the block's argument was its self. -/
def agrees (tables : List String) (defined answered : Bool) (sentTo : String) (schema : List Bool) : Bool :=
  decide (tables = [(createYield definition () ([] : List Nat)).cls, (changeYield table () ([] : List Nat) false).cls,
    (createYield definition () [0]).cls, (changeYield table () ([] : List Nat) true).cls]) &&
    !defined && answered && decide (sentTo = "ActiveRecord::ConnectionAdapters::SQLite3Adapter") &&
    schema.length = 3 && schema.all id

theorem agrees_sound (tables : List String) (defined answered : Bool) (sentTo : String) (schema : List Bool)
    (h : agrees tables defined answered sentTo schema = true) :
    tables = [definition (), table (), definition (), table ()] ∧ defined = false ∧ answered = true ∧
      sentTo = "ActiveRecord::ConnectionAdapters::SQLite3Adapter" ∧ ∀ b ∈ schema, b = true := by
  simp only [agrees, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true', List.all_eq_true, id] at h
  exact ⟨h.1.1.1.1.1, h.1.1.1.1.2, h.1.1.1.2, h.1.1.2, h.2⟩

end Sigfactory.Migrations

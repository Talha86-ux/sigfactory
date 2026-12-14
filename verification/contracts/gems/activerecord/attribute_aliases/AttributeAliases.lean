import Std

-- alias_attribute: Active Record resolves an alias to its column before it
-- reads, writes, or queries. So each use of the alias is that use of the
-- column, and the signatures must give both the same type.
namespace Sigfactory.AttributeAliases

/-- The attribute that Active Record reads for a supplied name. -/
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

/-- The type that the signatures give one key of a use, such as a key of
the hash that `where` takes. -/
def typed (table : List (String × String)) (key : String) : Option String :=
  (table.find? (fun entry => entry.1 == key)).map (·.2)

/-- Whether a use types the column, and types the alias as the column. -/
def aliased (table : List (String × String)) (name column : String) : Bool :=
  (typed table column).isSome && typed table name == typed table column

/-- A use that passes the check gives the alias the type of the attribute
that Active Record resolves it to. -/
theorem aliased_types_the_resolved_key (table : List (String × String)) (name column : String)
    (checked : aliased table name column = true) :
    typed table name = typed table (resolveAlias name column name) := by
  simp [aliased] at checked
  simp [resolveAlias, checked.2]

/-- A use that leaves the alias out does not pass. -/
theorem an_untyped_alias_is_refused (table : List (String × String)) (name column : String)
    (missing : typed table name = none) : aliased table name column = false := by
  cases found : typed table column <;> simp [aliased, missing, found]

end Sigfactory.AttributeAliases

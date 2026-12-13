-- Rack::Utils.status_code maps a status to an Integer. A Symbol is looked up
-- in the status table, then in the table of obsolete names, which warns, and
-- any other Symbol raises ArgumentError. Every other argument answers to_i.
-- The model follows the method body that web/status_code_observation.rb pins
-- by digest; it says nothing about a body with other lines.
import Std

namespace Railscan.StatusCode

-- A Symbol by its name, or a value whose to_i answered n. The premise that
-- to_i returns an Integer is the _ToI interface's, and Ruby does not check it.
inductive Arg where
  | sym (name : String)
  | toI (n : Int)
  deriving DecidableEq, Repr

inductive Outcome where
  | value (n : Int)
  | deprecated (n : Int)
  | argumentError
  deriving DecidableEq, Repr

abbrev Table := List (String × Int)

def lookup : Table → String → Option Int
  | [], _ => none
  | (key, code) :: rest, name => if key = name then some code else lookup rest name

def run (table obsolete : Table) : Arg → Outcome
  | .sym name =>
    match lookup table name with
    | some code => .value code
    | none =>
      match lookup obsolete name with
      | some code => .deprecated code
      | none => .argumentError
  | .toI n => .value n

-- The argument type of the signature: _ToI, or one of the Symbol literals.
def Declared (literals : List String) : Arg → Prop
  | .sym name => name ∈ literals
  | .toI _ => True

theorem lookup_of_mem {table : Table} {name : String}
    (h : name ∈ table.map Prod.fst) : ∃ code, lookup table name = some code := by
  induction table with
  | nil => simp at h
  | cons head rest ih =>
    obtain ⟨key, code⟩ := head
    by_cases same : key = name
    · exact ⟨code, by simp [lookup, same]⟩
    · simp only [List.map_cons, List.mem_cons] at h
      rcases h with h | h
      · exact absurd h.symm same
      · simpa [lookup, same] using ih h

-- Every call the signature admits returns an Integer without a warning,
-- when each literal is a key of the status table.
theorem sound {table obsolete : Table} {literals : List String}
    (covered : ∀ name ∈ literals, name ∈ table.map Prod.fst) :
    ∀ arg, Declared literals arg → ∃ n, run table obsolete arg = .value n
  | .sym name, h => by
    obtain ⟨code, found⟩ := lookup_of_mem (covered name h)
    exact ⟨code, by simp [run, found]⟩
  | .toI n, _ => ⟨n, rfl⟩

-- The signature admits every name of the status table.
theorem complete {table : Table} {literals : List String}
    (same : literals = table.map Prod.fst) :
    ∀ name ∈ table.map Prod.fst, Declared literals (.sym name) := by
  intro name h
  simpa [Declared, same] using h

-- A Symbol in neither table raises, so the type Symbol is too wide.
theorem symbol_too_wide {table obsolete : Table} {name : String}
    (absent : lookup table name = none) (unknown : lookup obsolete name = none) :
    run table obsolete (.sym name) = .argumentError := by
  simp [run, absent, unknown]

-- An obsolete name returns an Integer but warns; the signature leaves it out.
theorem obsolete_warns {table obsolete : Table} {name : String} {code : Int}
    (absent : lookup table name = none) (found : lookup obsolete name = some code) :
    run table obsolete (.sym name) = .deprecated code := by
  simp [run, absent, found]

end Railscan.StatusCode

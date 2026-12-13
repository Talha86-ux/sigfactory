-- Rack::Utils.status_code maps a status to an Integer. A Symbol is looked up
-- in the status table, then in the table of obsolete names, which warns, and
-- any other Symbol raises ArgumentError. Every other argument answers to_i.
-- The model follows the method body that web/status_code_observation.rb pins
-- by digest; it says nothing about a body with other lines.
import Std

namespace Sigfactory.StatusCode

-- A Symbol by its name, or a value whose to_i answered n. The premise that
-- to_i returns an Integer is the _ToI interface's, and Ruby does not check it.
inductive Arg where
  | sym (name : String)
  | toI (n : Int)
  -- nil answers to_i with 0, but `head` reads it as :ok first.
  | nil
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
  | .nil => .value 0

-- The argument type of the signature: _ToI, or one of the Symbol literals.
def Declared (literals : List String) : Arg → Prop
  | .sym name => name ∈ literals
  | .toI _ => True
  | .nil => True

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
  | .nil, _ => ⟨0, rfl⟩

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

-- ActionDispatch::Response.rack_status_code, for rack 3.1 and later: it
-- renames :unprocessable_entity to :unprocessable_content, then calls Rack.
def rename : Arg → Arg
  | .sym "unprocessable_entity" => .sym "unprocessable_content"
  | arg => arg

def railsRun (table obsolete : Table) (arg : Arg) : Outcome := run table obsolete (rename arg)

-- ActionController::Head#head, for an argument that is not a Hash: nil is :ok.
def headRun (table obsolete : Table) : Arg → Outcome
  | .nil => railsRun table obsolete (.sym "ok")
  | arg => railsRun table obsolete arg

theorem rename_declared {literals : List String} {arg : Arg}
    (target : "unprocessable_content" ∈ literals)
    (h : Declared ("unprocessable_entity" :: literals) arg) : Declared literals (rename arg) := by
  match arg, h with
  | .sym name, h =>
    by_cases same : name = "unprocessable_entity"
    · subst same; simpa [rename, Declared] using target
    · have : name ∈ literals := by simpa [Declared, same] using h
      simp [rename, Declared, same, this]
  | .toI _, _ => trivial
  | .nil, _ => trivial

-- Rails admits one more name than Rack, and every admitted call returns an
-- Integer without a warning.
theorem rails_sound {table obsolete : Table} {literals : List String}
    (covered : ∀ name ∈ literals, name ∈ table.map Prod.fst)
    (target : "unprocessable_content" ∈ literals) :
    ∀ arg, Declared ("unprocessable_entity" :: literals) arg →
      ∃ n, railsRun table obsolete arg = .value n := fun arg h =>
  sound covered (rename arg) (rename_declared target h)

theorem head_sound {table obsolete : Table} {literals : List String}
    (covered : ∀ name ∈ literals, name ∈ table.map Prod.fst)
    (target : "unprocessable_content" ∈ literals) (ok : "ok" ∈ literals) :
    ∀ arg, Declared ("unprocessable_entity" :: literals) arg →
      ∃ n, headRun table obsolete arg = .value n := by
  intro arg h
  cases arg with
  | nil => exact rails_sound covered target (.sym "ok") (List.mem_cons_of_mem _ ok)
  | sym name => exact rails_sound covered target (.sym name) h
  | toI n => exact rails_sound covered target (.toI n) h

end Sigfactory.StatusCode

import Std

namespace Sigfactory.RouteParameters

/-! The parameters of a request, as Rails merges them: the body, then the
query, then the segments of the path, each later one over an earlier key
of the same name. A segment that the route matched is text. -/

inductive Value where
  | text : String → Value
  | other : Value
  deriving DecidableEq

/-- The value of a key: the last pair that names it. -/
def lookup : List (String × Value) → String → Option Value
  | [], _ => none
  | (name, value) :: rest, key =>
    match lookup rest key with
    | some found => some found
    | none => if name == key then some value else none

def segments (path : List (String × String)) : List (String × Value) :=
  path.map fun pair => (pair.1, Value.text pair.2)

theorem lookup_append (outer inner : List (String × Value)) (key : String) :
    lookup (outer ++ inner) key =
      match lookup inner key with
      | some found => some found
      | none => lookup outer key := by
  induction outer with
  | nil => cases h : lookup inner key <;> simp [lookup, h]
  | cons head rest ih =>
    obtain ⟨name, value⟩ := head
    cases h : lookup inner key <;> simp_all [lookup]

theorem segment_lookup (path : List (String × String)) (key : String) :
    lookup (segments path) key = none ∨ ∃ text, lookup (segments path) key = some (.text text) := by
  induction path with
  | nil => simp [segments, lookup]
  | cons head rest ih =>
    obtain ⟨name, text⟩ := head
    simp only [segments, List.map, lookup] at *
    rcases ih with h | ⟨found, h⟩
    · rw [h]
      by_cases same : name = key
      · exact Or.inr ⟨text, by simp [same]⟩
      · exact Or.inl (by simp [same])
    · rw [h]
      exact Or.inr ⟨found, rfl⟩

theorem segment_found (path : List (String × String)) (key : String)
    (named : key ∈ path.map Prod.fst) : lookup (segments path) key ≠ none := by
  induction path with
  | nil => simp at named
  | cons head rest ih =>
    obtain ⟨name, text⟩ := head
    simp only [segments, List.map, lookup] at *
    cases h : lookup (List.map (fun pair => (pair.1, Value.text pair.2)) rest) key with
    | some found => simp
    | none =>
      by_cases same : name = key
      · simp [same]
      · simp at named
        rcases named with eq | ⟨other, inRest⟩
        · exact absurd eq.symm same
        · exact absurd h (ih (List.mem_map.mpr ⟨(key, other), inRest, rfl⟩))

/-- For every request: where the route's path names the key, the merged
parameters give the key as text, whatever the body and the query hold. -/
theorem required_segment_is_text (outer : List (String × Value)) (path : List (String × String)) (key : String)
    (named : key ∈ path.map Prod.fst) :
    ∃ text, lookup (outer ++ segments path) key = some (.text text) := by
  rw [lookup_append]
  rcases segment_lookup path key with h | ⟨text, h⟩
  · exact absurd h (segment_found path key named)
  · exact ⟨text, by rw [h]⟩

/-! The plan Ruby makes for one application: each read of `params[key]`,
the class whose `params` it reaches, whether nothing on its way writes
the key, and the required segments of each route that reaches it. -/

structure Read where
  holder : String
  key : String
  cleared : Bool
  routes : List (List String)

def held (read : Read) : Bool :=
  read.cleared && !read.routes.isEmpty && read.routes.all (·.contains read.key)

def typedKeys (written : List (String × List String)) (holder : String) : List String :=
  (written.filter (·.1 == holder)).flatMap (·.2)

/-- The checker: each key the written signatures type for a class is a
key that every read under that class's params holds. -/
def accepts (written : List (String × List String)) (reads : List Read) : Bool :=
  reads.all fun read => !(typedKeys written read.holder).contains read.key || held read

/-- For every application: a read that the accepted signatures type runs
only on routes that give its key as a required segment. -/
theorem typed_read_is_segment (written : List (String × List String)) (reads : List Read)
    (accepted : accepts written reads = true) (read : Read) (listed : read ∈ reads)
    (typed : (typedKeys written read.holder).contains read.key = true) :
    read.routes ≠ [] ∧ ∀ route ∈ read.routes, route.contains read.key = true := by
  simp only [accepts, List.all_eq_true] at accepted
  have h := accepted read listed
  simp only [typed, Bool.not_true, Bool.false_or, held, Bool.and_eq_true, Bool.not_eq_true',
    List.isEmpty_eq_false_iff, List.all_eq_true] at h
  exact ⟨h.1.2, h.2⟩

end Sigfactory.RouteParameters

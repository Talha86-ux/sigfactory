/- What a method that let, let!, subject, or subject! defines gives, for
   every application.

   `let` defines the method on the group's module with `define_method`,
   whose body is `__memoized.fetch_or_store(name) { super(&nil) }`, the
   block written with the call; `let!`, `subject`, and `subject!` go
   through `let`. Both kinds of memo, the threadsafe one and the other,
   have the body `@memoized.fetch(key) { @memoized[key] = yield }`, and
   `__init_memoized` makes a fresh one for each example. A later
   `define_method` of the same name on the module replaces the earlier.

   The model keeps a memo as a function from a key to a value or none.
   The first call in an example gives the block's value
   (`the_first_call_gives_the_block`), a later call gives the stored one
   whatever block it is given (`a_later_call_gives_the_first`), and
   another key is left alone (`other_keys_are_left`). A group's methods
   are a list of definitions, and the last of a name answers
   (`the_last_definition_answers`). So the method's type is the block's.
   Ruby decodes what the conformance saw. -/
namespace Sigfactory.MemoizedHelpers

variable {K V : Type} [DecidableEq K]

/-- `@memoized.fetch(key) { @memoized[key] = yield }`: the value, and
    the memo after. -/
def fetchOrStore (key : K) (block : V) (memo : K → Option V) : V × (K → Option V) :=
  match memo key with
  | some value => (value, memo)
  | none => (block, fun other => if other = key then some block else memo other)

theorem the_first_call_gives_the_block (key : K) (block : V) : (fetchOrStore key block (fun _ => none)).1 = block := rfl

theorem a_later_call_gives_the_first (key : K) (block block' : V) (memo : K → Option V) :
    (fetchOrStore key block' (fetchOrStore key block memo).2).1 = (fetchOrStore key block memo).1 := by
  unfold fetchOrStore
  cases h : memo key with
  | some value => simp [h]
  | none => simp

theorem other_keys_are_left (key other : K) (block : V) (memo : K → Option V) (ne : other ≠ key) :
    (fetchOrStore key block memo).2 other = memo other := by
  unfold fetchOrStore
  cases memo key <;> simp [ne]

/-- The method of a name: the last definition of it on the module. -/
def answer (name : K) (defs : List (K × V)) : Option V := (defs.reverse.find? (·.1 = name)).map (·.2)

theorem the_last_definition_answers (name : K) (earlier : List (K × V)) (body : V) :
    answer name (earlier ++ [(name, body)]) = some body := by
  simp [answer]

/-- The checker `certify` asks about one run: each kind of helper the
    contract names was seen to give the block's object, and no other kind
    was seen. -/
def agrees (named : List String) (seen : List (String × Bool)) : Bool :=
  !named.isEmpty && named.all (fun kind => seen.contains (kind, true)) &&
    seen.all (fun (kind, same) => named.contains kind && same)

theorem agrees_sound (named : List String) (seen : List (String × Bool)) (h : agrees named seen = true) :
    ∀ kind ∈ named, (kind, true) ∈ seen := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  exact h.1.2

end Sigfactory.MemoizedHelpers

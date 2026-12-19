/- The keys of a controller's session and flash, for every application.

   Both session classes and the flash keep a Ruby hash, and every body
   that puts a key into it converts the key with to_s: a write, an
   update (stringify_keys), a load of the stored session
   (stringify_keys), and the flash's writers. Every read, key?, delete,
   and fetch converts its key the same way. So, whatever the code does
   with these methods, every key of the hash is a String, which is why
   keys gives Array[String], and a read by a Symbol and by the String of
   the same name agree. A body that put its key in as given, as the
   options hash of a session does, would break `keys_are_strings`; the
   theorem `a_write_as_given_breaks_it` shows that.

   A value read back is whatever was stored: the model keeps values
   abstract, as the untyped result says. The checker replays the
   conformance's calls in the model and compares what the conformance
   saw. Ruby decodes the observations of one run. -/
namespace Sigfactory.FlashAndSession

/-- A key as Ruby passes it. `N` is the type of names. -/
inductive Key (N : Type) where
  | str (name : N)
  | sym (name : N)
  deriving DecidableEq

/-- key.to_s: a Symbol's name, or the String itself. -/
def Key.toS {N : Type} : Key N → N
  | .str name => name
  | .sym name => name

def Key.isStr {N : Type} : Key N → Bool
  | .str _ => true
  | .sym _ => false

section
variable {N V : Type} [DecidableEq N]

/-- The Ruby hash: its pairs in insertion order. -/
abbrev Store (N V : Type) := List (Key N × V)

/-- Hash#[]=: a key that is there keeps its place, a new one goes last. -/
def put (store : Store N V) (key : Key N) (value : V) : Store N V :=
  if store.any (fun pair => pair.1 = key) then store.map (fun pair => if pair.1 = key then (key, value) else pair)
  else store ++ [(key, value)]

def remove (store : Store N V) (key : Key N) : Store N V :=
  store.filter (fun pair => pair.1 ≠ key)

/-- stringify_keys. -/
def stringify (hash : List (Key N × V)) : Store N V :=
  hash.map (fun pair => (.str pair.1.toS, pair.2))

/-- What the code does to the session or the flash with the methods the
    contract types, and the store's load. -/
inductive Op (N V : Type) where
  | write (key : Key N) (value : V)
  | delete (key : Key N)
  | update (hash : List (Key N × V))
  | load (hash : List (Key N × V))

def apply (store : Store N V) : Op N V → Store N V
  | .write key value => put store (.str key.toS) value
  | .delete key => remove store (.str key.toS)
  | .update hash => (stringify hash).foldl (fun s pair => put s pair.1 pair.2) store
  | .load hash => stringify hash

def run (start : Store N V) (ops : List (Op N V)) : Store N V := ops.foldl apply start

def read (store : Store N V) (key : Key N) : Option V := store.lookup (.str key.toS)

def hasKey (store : Store N V) (key : Key N) : Bool := (read store key).isSome

def keys (store : Store N V) : List (Key N) := store.map (·.1)

/-- Every key of the hash is a String. -/
def allStrings (store : Store N V) : Bool := store.all (fun pair => pair.1.isStr)

theorem put_keeps_strings (store : Store N V) (key : Key N) (value : V)
    (hs : allStrings store = true) (hk : key.isStr = true) : allStrings (put store key value) = true := by
  unfold put allStrings at *
  split
  · simp only [List.all_map, List.all_eq_true, Function.comp_def] at *
    intro pair mem
    split
    · exact hk
    · exact hs pair mem
  · simp only [List.all_append, hs, List.all_cons, hk, List.all_nil, Bool.and_self]

theorem remove_keeps_strings (store : Store N V) (key : Key N) (hs : allStrings store = true) :
    allStrings (remove store key) = true := by
  unfold remove allStrings at *
  simp only [List.all_eq_true, List.mem_filter] at *
  intro pair mem
  exact hs pair mem.1

omit [DecidableEq N] in
theorem stringify_gives_strings (hash : List (Key N × V)) : allStrings (stringify hash) = true := by
  simp [allStrings, stringify, Key.isStr]

theorem puts_keep_strings (store : Store N V) (pairs : List (Key N × V)) (hs : allStrings store = true)
    (each : ∀ pair ∈ pairs, pair.1.isStr = true) :
    allStrings (pairs.foldl (fun s pair => put s pair.1 pair.2) store) = true := by
  induction pairs generalizing store with
  | nil => exact hs
  | cons pair rest ih =>
    simp only [List.foldl_cons]
    exact ih _ (put_keeps_strings store pair.1 pair.2 hs (each pair (by simp))) (fun p mem => each p (by simp [mem]))

theorem apply_keeps_strings (store : Store N V) (op : Op N V) (hs : allStrings store = true) :
    allStrings (apply store op) = true := by
  cases op with
  | write key value => exact put_keeps_strings store _ value hs rfl
  | delete key => exact remove_keeps_strings store _ hs
  | load hash => exact stringify_gives_strings hash
  | update hash =>
    simp only [apply]
    exact puts_keep_strings store _ hs (by simpa [allStrings] using stringify_gives_strings hash)

/-- Whatever the code does, every key is a String: keys gives Strings. -/
theorem keys_are_strings (start : Store N V) (ops : List (Op N V)) (hs : allStrings start = true) :
    ∀ key ∈ keys (run start ops), key.isStr = true := by
  have : allStrings (run start ops) = true := by
    induction ops generalizing start with
    | nil => exact hs
    | cons op rest ih => exact ih _ (apply_keeps_strings start op hs)
  simpa [keys, allStrings] using this

/-- A read by a Symbol and by the String of the same name agree. -/
theorem either_spelling (store : Store N V) (name : N) : read store (.sym name) = read store (.str name) := rfl

end

/-- A hash whose writer puts the key in as given keeps a Symbol key. -/
theorem a_write_as_given_breaks_it :
    allStrings (put ([] : Store Nat Nat) (.sym 0) 1) = false := by decide

/-- A value as the conformance hands it over. `self` is how it writes the
    flash itself, as delete and discard with no key give it. -/
inductive Value where
  | int (value : Int)
  | text (value : String)
  | self
  | nil_
  | other
  deriving DecidableEq

/-- fetch: the value, else the default, else the block's value for the
    String key, else KeyError (none). -/
def fetch (store : Store String Value) (key : Key String) (default : Option Value)
    (block : Option (String → Value)) : Option Value :=
  match read store key, default, block with
  | some value, _, _ => some value
  | none, some value, _ => some value
  | none, none, some call => some (call key.toS)
  | none, none, none => none

/-- What the conformance saw of one session class. -/
structure SessionSeen where
  reads : Value × Value
  keys : List String
  held : Bool × Bool
  deleted : Value
  fetched : Value × Value
  toH : Bool
  deriving DecidableEq

def names (store : Store String Value) : List String := (keys store).map Key.toS

/-- The conformance's calls on a session that starts empty. -/
def sessionScript : SessionSeen :=
  let written := apply [] (.write (.sym "count") (.int 1))
  let removed := apply written (.delete (.sym "count"))
  { reads := ((read written (.sym "count")).getD .nil_, (read written (.str "count")).getD .nil_),
    keys := names written,
    held := (hasKey written (.sym "count"), hasKey removed (.str "count")),
    deleted := (read written (.sym "count")).getD .nil_,
    fetched := ((fetch removed (.sym "missing") (some (.text "none")) none).getD .nil_,
      (fetch removed (.sym "missing") none (some fun _ => .text "absent")).getD .nil_),
    toH := true }

/-- What the conformance saw of the flash. -/
structure FlashSeen where
  reads : Value × Value
  keys : List String
  held : Bool × Bool
  results : List Value
  deriving DecidableEq

/-- keep and discard: the flash with no key, the value of a key. -/
def keepOrDiscard (store : Store String Value) : Option (Key String) → Value
  | none => .self
  | some key => (read store key).getD .nil_

/-- The conformance's calls on a request's flash: a write, a write
    through now (which writes into the flash), the reads, keys, key?,
    and delete, keep, and discard. -/
def flashScript : FlashSeen :=
  let written := run [] [.write (.sym "notice") (.text "Saved"), .write (.sym "alert") (.text "Now")]
  let removed := apply written (.delete (.sym "alert"))
  { reads := ((read written (.str "notice")).getD .nil_, (read written (.sym "alert")).getD .nil_),
    keys := names written,
    held := (hasKey written (.sym "notice"), hasKey written (.sym "missing")),
    results := [.self, keepOrDiscard removed (some (.sym "notice")), keepOrDiscard removed none] }

/-- Each session class and the flash answered as the model does. -/
def agrees (sessions : List SessionSeen) (flash : FlashSeen) : Bool :=
  !sessions.isEmpty && sessions.all (fun seen => decide (seen = sessionScript)) && decide (flash = flashScript)

theorem agrees_sound (sessions : List SessionSeen) (flash : FlashSeen) (h : agrees sessions flash = true) :
    (∀ seen ∈ sessions, seen = sessionScript) ∧ flash = flashScript := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact ⟨h.1.2, h.2⟩

end Sigfactory.FlashAndSession

/- What the readers delegated_type makes give, for every application.

   For each listed class name, `define_delegated_type_methods` defines a
   predicate, `public_send(role_type) == type`, and a reader,
   `public_send(role) if public_send(query)`. The role's own reader is a
   polymorphic belongs_to, which finds the class from the name the type
   column holds; the record it gives is of that class or of a subclass,
   which stores its base class's name.

   So the predicate is a bool, true exactly when the column holds the
   listed name (`predicate_holds_iff`), and the reader gives nil unless
   it holds (`reader_nil_otherwise`) and else the role's record, which
   is of the listed class or a subclass of it (`reader_gives_listed`):
   `() -> ::Listed?`. Ruby decodes the observations of one run. -/
namespace Sigfactory.DelegatedTypes

section
variable {Name Obj Cls : Type} [DecidableEq Name]

/-- The predicate `<singular>?`: the type column equals the listed name. -/
def predicate (stored : Option Name) (listed : Name) : Bool := decide (stored = some listed)

/-- The reader `<singular>`: the role's record when the predicate
    holds, else nil. -/
def reader (role : Option Obj) (stored : Option Name) (listed : Name) : Option Obj :=
  if predicate stored listed then role else none

theorem predicate_holds_iff (stored : Option Name) (listed : Name) :
    predicate stored listed = true ↔ stored = some listed := by simp [predicate]

theorem reader_nil_otherwise (role : Option Obj) (stored : Option Name) (listed : Name) (h : stored ≠ some listed) :
    reader role stored listed = none := by simp [reader, predicate, h]

/-- The role's reader gives a record of the class the stored name finds,
    or of a subclass of it (`isA`), as the polymorphic belongs_to does.
    Under that, what the delegated reader gives is of the listed class. -/
theorem reader_gives_listed (isA : Obj → Cls → Prop) (classOf : Name → Cls) (role : Option Obj)
    (stored : Option Name) (listed : Name) (object : Obj)
    (premise : ∀ o, role = some o → ∃ name, stored = some name ∧ isA o (classOf name))
    (h : reader role stored listed = some object) : isA object (classOf listed) := by
  unfold reader predicate at h
  by_cases hs : stored = some listed
  · simp [hs] at h
    obtain ⟨name, hname, hisa⟩ := premise object h
    rw [hs] at hname
    cases hname
    exact hisa
  · simp [hs] at h

end

/-- The listed classes of the conformance's model, in order. -/
def listed : List String := ["SigfactoryCarton", "SigfactoryParcels::Pouch"]

/-- The subclasses among the conformance's classes, with their base. -/
def subclasses : List (String × String) := [("SigfactoryCrate", "SigfactoryCarton")]

/-- A class is the other or a subclass of it. -/
def isA (shown base : String) : Bool := decide (shown = base) || subclasses.contains (shown, base)

/-- One stored delegate: each predicate, the class each reader gave, and
    the class the role's own reader gave. The reader gave the role's
    record when its predicate held and nil when it did not, the record
    is of the listed class, and at most one predicate held. -/
def row (first : Bool) (firstClass : String) (second : Bool) (secondClass : String) (role : String) : Bool :=
  let one (holds : Bool) (gave : String) (name : String) :=
    if holds then decide (gave = role) && isA role name else decide (gave = "NilClass")
  one first firstClass "SigfactoryCarton" && one second secondClass "SigfactoryParcels::Pouch" && !(first && second)

/-- What the conformance saw for each stored delegate. -/
def agrees (rows : List (Bool × String × Bool × String × String)) : Bool :=
  !rows.isEmpty && rows.all (fun (first, firstClass, second, secondClass, role) => row first firstClass second secondClass role)

theorem agrees_sound (rows : List (Bool × String × Bool × String × String)) (h : agrees rows = true) :
    ∀ r ∈ rows, row r.1 r.2.1 r.2.2.1 r.2.2.2.1 r.2.2.2.2 = true := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true] at h
  exact h.2

end Sigfactory.DelegatedTypes

/-!
Receiver-reachability step lemma for Core Ruby.

Responsibility: prove `receiver_reach_sound`, showing that an instance-variable
write on an object `oid` whose class is not `c` cannot violate `IvarInv c x ts`,
even when the written value is outside `ts`. Operational rules for mixins,
singleton defs, constant aliases, method aliases, and ancestor-chain dispatch
live directly in `verification/lean/CoreRuby.lean`.

Boundary: standalone Lean 4 step lemma with no `sorry` and no custom axioms.
-/

namespace Sigfactory.CoreRubyPrecision

abbrev ClassId := String
abbrev IvarName := String
abbrev MethodName := String
abbrev ObjId := Nat

inductive Ty where
  | int
  | str
  | nil
  | bool
  | sym
  | named (c : ClassId)
  | untyped
  deriving DecidableEq, Repr

inductive Val where
  | int (n : Int)
  | str (s : String)
  | nil
  | bool (b : Bool)
  | sym (s : String)
  | obj (id : ObjId) (klass : ClassId)
  deriving DecidableEq, Repr

def Val.hasTy : Val → Ty → Prop
  | _, .untyped => True
  | .int _, .int => True
  | .str _, .str => True
  | .nil, .nil => True
  | .bool _, .bool => True
  | .sym _, .sym => True
  | .obj _ c, .named c' => c = c'
  | _, _ => False

def Val.inUnion (v : Val) (ts : List Ty) : Prop :=
  ∃ t ∈ ts, v.hasTy t

structure Obj where
  klass : ClassId
  ivars : IvarName → Val

structure State where
  heap : ObjId → Option Obj

def IvarInv (c : ClassId) (x : IvarName) (ts : List Ty) (s : State) : Prop :=
  ∀ oid o, s.heap oid = some o → o.klass = c → (o.ivars x).inUnion ts

def State.writeIvar (s : State) (oid : ObjId) (y : IvarName) (v : Val) : State :=
  { heap := fun id =>
      if id = oid then
        match s.heap oid with
        | some o => some { o with ivars := fun z => if z = y then v else o.ivars z }
        | none => none
      else
        s.heap id }

/-- A write executed on `oid` whose class is `o.klass` cannot violate
`IvarInv c x ts` when `o.klass ≠ c`, even if the written value `v` is not in `ts`. -/
theorem receiver_reach_sound {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State} {oid : ObjId} {y : IvarName} {v : Val}
    (hinv : IvarInv c x ts s)
    (hreach : ∀ o, s.heap oid = some o → o.klass = c → y = x → v.inUnion ts) :
    IvarInv c x ts (s.writeIvar oid y v) := by
  intro id o ho hklass
  simp only [State.writeIvar] at ho
  by_cases hid : id = oid
  · subst hid
    simp only [↓reduceIte] at ho
    cases hso : s.heap id with
    | none => simp [hso] at ho
    | some o0 =>
      simp [hso] at ho
      subst ho
      by_cases hyx : x = y
      · subst hyx
        simp only [↓reduceIte]
        exact hreach o0 hso hklass rfl
      · simp only [hyx, ↓reduceIte]
        exact hinv id o0 hso hklass
  · simp only [hid, ↓reduceIte] at ho
    exact hinv id o ho hklass

end Sigfactory.CoreRubyPrecision

#print axioms Sigfactory.CoreRubyPrecision.receiver_reach_sound

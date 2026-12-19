/-!
Precision lemmas for the Core Ruby instance-variable type rule.

Responsibility: prove five soundness-preserving precision lemmas on top of
Core Ruby so the checker can narrow `havoc` without losing soundness:
1. Receiver reachability (`receiver_reach_sound`): writes in a class or module
   that cannot reach class `c` do not affect `c`'s instance-variable invariant.
2. Literal `include`/`prepend`/`extend` (`mixin_preserves_inv`): adding a
   resolved module to a host's ancestor list does not mutate heap ivars.
3. Singleton `def` on a class (`singleton_def_preserves_inv`): writing to a
   class's singleton method table does not mutate instance heap ivars.
4. Constant writes (`const_write_preserves_inv`): binding a constant (value
   or resolved class alias) does not mutate heap ivars.
5. Literal `alias` / `alias_method` (`alias_preserves_inv`): copying a method
   body in a class's method table preserves `methodsFrom` and heap ivars.

Boundary: standalone Lean 4 lemmas with no `sorry` and no custom axioms.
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

/-- Extended runtime state with instance method tables, singleton method tables,
ancestor lists, and constant bindings. -/
structure State (Body : Type) where
  heap : ObjId → Option Obj
  methods : ClassId → MethodName → Option Body
  singletonMethods : ClassId → MethodName → Option Body
  ancestors : ClassId → List ClassId
  consts : ClassId → Option ClassId

/-- Heap invariant for `(c, x, ts)`: every object of class `c` on the heap
has `@x` in `ts`. -/
def IvarInv {Body : Type} (c : ClassId) (x : IvarName) (ts : List Ty) (s : State Body) : Prop :=
  ∀ oid o, s.heap oid = some o → o.klass = c → (o.ivars x).inUnion ts

/-- Update `@y` on object `oid`. -/
def State.writeIvar {Body : Type} (s : State Body) (oid : ObjId) (y : IvarName) (v : Val) : State Body :=
  { s with
    heap := fun id =>
      if id = oid then
        match s.heap oid with
        | some o => some { o with ivars := fun z => if z = y then v else o.ivars z }
        | none => none
      else
        s.heap id }

/-! ### Lemma 1: Receiver reachability -/

/-- A write executed on `oid` whose class is `o.klass` cannot violate
`IvarInv c x ts` when `o.klass ≠ c`, even if the written value `v` is not in `ts`.
Consequently, writes in classes/modules that never execute with `self` of class `c`
(as decided by `Receivers.shared?`) do not need to be included in `ts`. -/
theorem receiver_reach_sound {Body : Type} {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State Body} {oid : ObjId} {y : IvarName} {v : Val}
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

/-! ### Lemma 2: Literal `include` / `prepend` / `extend` -/

/-- Adding a resolved module `mod` to `host`'s ancestor list does not mutate
the heap, so it preserves `IvarInv c x ts`. -/
def State.addAncestor {Body : Type} (s : State Body) (host mod : ClassId) : State Body :=
  { s with ancestors := fun k => if k = host then mod :: s.ancestors k else s.ancestors k }

theorem mixin_preserves_inv {Body : Type} {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State Body} {host mod : ClassId}
    (hinv : IvarInv c x ts s) :
    IvarInv c x ts (s.addAncestor host mod) :=
  hinv

/-! ### Lemma 3: Singleton `def` (`def self.m`) -/

/-- Defining a singleton method on class `target` updates `singletonMethods`
without mutating `heap`, so it preserves `IvarInv c x ts`. -/
def State.defineSingleton {Body : Type} (s : State Body) (target : ClassId)
    (m : MethodName) (body : Body) : State Body :=
  { s with
    singletonMethods := fun k n =>
      if k = target ∧ n = m then some body else s.singletonMethods k n }

theorem singleton_def_preserves_inv {Body : Type} {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State Body} {target : ClassId} {m : MethodName} {body : Body}
    (hinv : IvarInv c x ts s) :
    IvarInv c x ts (s.defineSingleton target m body) :=
  hinv

/-! ### Lemma 4: Constant write (`CONST = ...` or `Box = Crate`) -/

/-- Binding a constant name to a resolved target updates `consts` without
mutating `heap`, so it preserves `IvarInv c x ts`. -/
def State.writeConst {Body : Type} (s : State Body) (name target : ClassId) : State Body :=
  { s with consts := fun k => if k = name then some target else s.consts k }

theorem const_write_preserves_inv {Body : Type} {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State Body} {name target : ClassId}
    (hinv : IvarInv c x ts s) :
    IvarInv c x ts (s.writeConst name target) :=
  hinv

/-! ### Lemma 5: Literal `alias` / `alias_method` -/

/-- Copying `oldName`'s method body to `newName` on class `target`. -/
def State.aliasMethod {Body : Type} (s : State Body) (target : ClassId)
    (newName oldName : MethodName) : State Body :=
  { s with
    methods := fun k n =>
      if k = target ∧ n = newName then s.methods target oldName else s.methods k n }

/-- Every method body in `s.methods` satisfies predicate `P` (e.g., comes from
the program's havoc-free method bodies). -/
def State.methodsSatisfy {Body : Type} (P : Body → Prop) (s : State Body) : Prop :=
  ∀ k n b, s.methods k n = some b → P b

/-- Literal `alias` / `alias_method` preserves both `IvarInv c x ts` and
`methodsSatisfy P`. -/
theorem alias_preserves_inv {Body : Type} {P : Body → Prop}
    {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State Body} {target : ClassId} {newName oldName : MethodName}
    (hinv : IvarInv c x ts s)
    (hmeth : s.methodsSatisfy P) :
    IvarInv c x ts (s.aliasMethod target newName oldName) ∧
    (s.aliasMethod target newName oldName).methodsSatisfy P := by
  refine ⟨hinv, ?_⟩
  intro k n b hb
  simp only [State.aliasMethod] at hb
  by_cases hkn : k = target ∧ n = newName
  · simp only [hkn] at hb
    exact hmeth target oldName b hb
  · simp only [hkn, ↓reduceIte] at hb
    exact hmeth k n b hb

end Sigfactory.CoreRubyPrecision

#print axioms Sigfactory.CoreRubyPrecision.receiver_reach_sound
#print axioms Sigfactory.CoreRubyPrecision.mixin_preserves_inv
#print axioms Sigfactory.CoreRubyPrecision.singleton_def_preserves_inv
#print axioms Sigfactory.CoreRubyPrecision.const_write_preserves_inv
#print axioms Sigfactory.CoreRubyPrecision.alias_preserves_inv

/-!
Core Ruby operational semantics with havoc, reachability-bounded ancestor
dispatch, mixins, singleton defs & dispatch, constant aliases, method aliases,
and soundness of the reachability-filtered instance-variable type rule.

Responsibility: define one small first-order core language for Ruby with an
explicit `havoc` construct, a reachability upper bound `Reach` over class/module
ancestors (covering implicit Object/Kernel/BasicObject, resolved constant
aliases, and literal mixins), and prove `inferIvarType_sound` over `Eval`
counting only writes whose owner can reach class `c`.

Boundary: this file does not model Steep's type inference, Prism parsing, or
Rails callbacks. Expression types are supplied as a hypothesis parameter,
matching `Hypotheses.lean`.
-/

namespace Sigfactory.CoreRuby

abbrev ClassId := String
abbrev IvarName := String
abbrev MethodName := String
abbrev ObjId := Nat

/-- Reachability upper bound: `reach c owner = true` means `owner` can be an
ancestor of `c` at runtime (including `c` itself, superclasses, subclasses,
literal mixins, resolved constant aliases, and implicit Object/Kernel/BasicObject). -/
abbrev Reach := ClassId → ClassId → Bool

/-- Abstract types in the core language. -/
inductive Ty where
  | int
  | str
  | nil
  | bool
  | sym
  | named (c : ClassId)
  | untyped
  deriving DecidableEq, Repr

/-- Runtime values in the core language. -/
inductive Val where
  | int (n : Int)
  | str (s : String)
  | nil
  | bool (b : Bool)
  | sym (s : String)
  | obj (id : ObjId) (klass : ClassId)
  deriving DecidableEq, Repr

/-- A runtime value belongs to a single abstract type. -/
def Val.hasTy : Val → Ty → Prop
  | _, .untyped => True
  | .int _, .int => True
  | .str _, .str => True
  | .nil, .nil => True
  | .bool _, .bool => True
  | .sym _, .sym => True
  | .obj _ c, .named c' => c = c'
  | _, _ => False

/-- A runtime value belongs to a union of abstract types. -/
def Val.inUnion (v : Val) (ts : List Ty) : Prop :=
  ∃ t ∈ ts, v.hasTy t

/-- Core Ruby expressions. -/
inductive Expr where
  | lit (t : Ty)
  | ivarRead (name : IvarName)
  | ivarWrite (name : IvarName) (rhs : Expr)
  | seq (first second : Expr)
  | branch (cond thenBranch elseBranch : Expr)
  | loop (cond body : Expr)
  | call (recv : Option Expr) (name : MethodName) (args : List Expr) (blk : Option Expr)
  | mixin (host : ClassId) (mod : ClassId)
  | singletonDef (target : ClassId) (name : MethodName) (body : Expr)
  | singletonCall (target : ClassId) (name : MethodName) (args : List Expr)
  | constAlias (name : ClassId) (target : ClassId)
  | aliasMethod (target : ClassId) (newName : MethodName) (oldName : MethodName)
  | havoc (reason : String)
  deriving Repr

structure MethodDef where
  name : MethodName
  body : Expr
  deriving Repr

structure ClassDef where
  name : ClassId
  superclass : Option ClassId
  methods : List MethodDef
  deriving Repr

structure Program where
  classes : List ClassDef
  topLevel : List Expr
  deriving Repr

/-- An object on the heap has a class and an instance-variable table. -/
structure Obj where
  klass : ClassId
  ivars : IvarName → Val

/-- Runtime state: heap of objects, mutable class method tables, singleton
method tables, ancestor chains, and constant alias bindings. -/
structure State where
  heap : ObjId → Option Obj
  methods : ClassId → MethodName → Option Expr
  singletonMethods : ClassId → MethodName → Option Expr
  ancestors : ClassId → List ClassId
  consts : ClassId → Option ClassId

/-- Update one instance variable on one object in the heap. -/
def State.writeIvar (s : State) (oid : ObjId) (x : IvarName) (v : Val) : State :=
  { s with
    heap := fun id =>
      if id = oid then
        match s.heap oid with
        | some o => some { o with ivars := fun y => if y = x then v else o.ivars y }
        | none => none
      else
        s.heap id }

def State.addAncestor (s : State) (host mod : ClassId) : State :=
  { s with ancestors := fun k => if k = host then mod :: s.ancestors k else s.ancestors k }

def State.defineSingleton (s : State) (target : ClassId) (m : MethodName) (body : Expr) : State :=
  { s with
    singletonMethods := fun k n =>
      if k = target ∧ n = m then some body else s.singletonMethods k n }

def State.writeConst (s : State) (name target : ClassId) : State :=
  { s with consts := fun k => if k = name then some target else s.consts k }

def State.copyMethod (s : State) (target : ClassId) (newName oldName : MethodName) : State :=
  { s with
    methods := fun k n =>
      if k = target ∧ n = newName then s.methods target oldName else s.methods k n }

/-- A state's instance method table only holds method bodies belonging to the
named owner class/module in `p.classes`. -/
def State.methodsFrom (p : Program) (s : State) : Prop :=
  ∀ owner m body, s.methods owner m = some body →
    ∃ cls ∈ p.classes, cls.name = owner ∧ ∃ md ∈ cls.methods, md.body = body

/-- Every ancestor of `c` in `s.ancestors c` (plus `c` itself) is within `reach c`. -/
def State.ancestorsWithin (reach : Reach) (c : ClassId) (s : State) : Prop :=
  ∀ anc ∈ c :: s.ancestors c, reach c anc = true

mutual
  /-- Does an expression contain any `havoc`? -/
  def Expr.hasHavoc : Expr → Bool
    | .lit _ => false
    | .ivarRead _ => false
    | .ivarWrite _ rhs => rhs.hasHavoc
    | .seq e1 e2 => e1.hasHavoc || e2.hasHavoc
    | .branch c t e => c.hasHavoc || t.hasHavoc || e.hasHavoc
    | .loop c b => c.hasHavoc || b.hasHavoc
    | .call recv _ args blk =>
        Expr.optHasHavoc recv ||
        Expr.listHasHavoc args ||
        Expr.optHasHavoc blk
    | .mixin _ _ => false
    | .singletonDef _ _ body => body.hasHavoc
    | .singletonCall _ _ args => Expr.listHasHavoc args
    | .constAlias _ _ => false
    | .aliasMethod _ _ _ => false
    | .havoc _ => true

  def Expr.optHasHavoc : Option Expr → Bool
    | some e => e.hasHavoc
    | none => false

  def Expr.listHasHavoc : List Expr → Bool
    | [] => false
    | e :: es => e.hasHavoc || Expr.listHasHavoc es
end

def Program.hasHavoc (p : Program) : Bool :=
  p.classes.any (fun c => c.methods.any (fun m => m.body.hasHavoc)) ||
  p.topLevel.any Expr.hasHavoc

/-- Every singleton method body in `s.singletonMethods` is havoc-free. -/
def State.singletonsHavocFree (s : State) : Prop :=
  ∀ k m body, s.singletonMethods k m = some body → body.hasHavoc = false

mutual
  /-- Collect all RHS expressions written to `@x` inside an expression. -/
  def Expr.writesTo (x : IvarName) : Expr → List Expr
    | .lit _ => []
    | .ivarRead _ => []
    | .ivarWrite y rhs =>
        let rest := rhs.writesTo x
        if y == x then rhs :: rest else rest
    | .seq e1 e2 => e1.writesTo x ++ e2.writesTo x
    | .branch c t e => c.writesTo x ++ t.writesTo x ++ e.writesTo x
    | .loop c b => c.writesTo x ++ b.writesTo x
    | .call recv _ args blk =>
        Expr.optWritesTo x recv ++
        Expr.listWritesTo x args ++
        Expr.optWritesTo x blk
    | .mixin _ _ => []
    | .singletonDef _ _ _ => []
    | .singletonCall _ _ args => Expr.listWritesTo x args
    | .constAlias _ _ => []
    | .aliasMethod _ _ _ => []
    | .havoc _ => []

  def Expr.optWritesTo (x : IvarName) : Option Expr → List Expr
    | some e => e.writesTo x
    | none => []

  def Expr.listWritesTo (x : IvarName) : List Expr → List Expr
    | [] => []
    | e :: es => e.writesTo x ++ Expr.listWritesTo x es
end

/-- Collect only writes to `@x` whose defining class/module can reach `c`
under `reach` (plus top-level writes). Writes in unrelated classes or unused
modules where `reach c cls.name = false` are excluded. -/
def Program.writesReachable (reach : Reach) (c : ClassId) (x : IvarName) (p : Program) : List Expr :=
  (p.classes.filter (fun cls => reach c cls.name)).flatMap
    (fun cls => cls.methods.flatMap (fun m => m.body.writesTo x)) ++
  p.topLevel.flatMap (Expr.writesTo x)

/-- Map a list of expressions through an expression-type hypothesis `exprTy`. -/
def mapOption {α β : Type} (f : α → Option β) : List α → Option (List β)
  | [] => some []
  | a :: as =>
      match f a, mapOption f as with
      | some b, some bs => some (b :: bs)
      | _, _ => none

theorem mapOption_mem {α β : Type} {f : α → Option β} {xs : List α} {ys : List β}
    (h : mapOption f xs = some ys) :
    ∀ x ∈ xs, ∃ y ∈ ys, f x = some y := by
  induction xs generalizing ys with
  | nil => intro x hx; cases hx
  | cons a as ih =>
    simp only [mapOption] at h
    cases hfa : f a with
    | none => simp [hfa] at h
    | some b =>
      cases hmas : mapOption f as with
      | none => simp [hfa, hmas] at h
      | some bs =>
        simp [hfa, hmas] at h
        subst h
        intro x hx
        cases hx with
        | head => exact ⟨b, List.Mem.head _, hfa⟩
        | tail _ hmem =>
          obtain ⟨y, hy, hfy⟩ := ih hmas x hmem
          exact ⟨y, List.Mem.tail _ hy, hfy⟩

/-- The reachability-filtered instance-variable type rule:
If `p` contains any `havoc`, return `none` (`untyped`).
Otherwise, collect only the writes to `@x` whose owner satisfies `reach c owner`,
type each RHS via `exprTy`, and include `Ty.nil` for unset reads. -/
def inferIvarType (exprTy : Expr → Option Ty) (reach : Reach) (p : Program)
    (c : ClassId) (x : IvarName) : Option (List Ty) :=
  if p.hasHavoc then
    none
  else
    match mapOption exprTy (p.writesReachable reach c x) with
    | some ts => some (Ty.nil :: ts)
    | none => none

/-- State invariant:
1. Every object of class `c` in `s.heap` has `@x` in `ts`.
2. Every method body in `s.methods` comes from its owning class in `p.classes`.
3. Every ancestor of `c` in `s.ancestors c` is within `reach c`.
4. Every singleton method body in `s.singletonMethods` is havoc-free. -/
def IvarInv (p : Program) (reach : Reach) (c : ClassId) (x : IvarName) (ts : List Ty) (s : State) : Prop :=
  (∀ oid o, s.heap oid = some o → o.klass = c → (o.ivars x).inUnion ts) ∧
  s.methodsFrom p ∧
  s.ancestorsWithin reach c ∧
  s.singletonsHavocFree

mutual
  /-- Big-step operational semantics of Core Ruby with reachability-bounded
  ancestor dispatch, mixins, singleton defs & singleton dispatch, constant
  aliases, and method aliases. -/
  inductive Eval (p : Program) (reach : Reach) (c : ClassId) :
      ObjId → Expr → State → State → Val → Prop where
    | lit {self t s v} :
        v.hasTy t →
        Eval p reach c self (.lit t) s s v
    | ivarRead {self x s o} :
        s.heap self = some o →
        Eval p reach c self (.ivarRead x) s s (o.ivars x)
    | ivarWrite {self x rhs s1 s2 v} :
        Eval p reach c self rhs s1 s2 v →
        Eval p reach c self (.ivarWrite x rhs) s1 (s2.writeIvar self x v) v
    | seq {self e1 e2 s1 s2 s3 v1 v2} :
        Eval p reach c self e1 s1 s2 v1 →
        Eval p reach c self e2 s2 s3 v2 →
        Eval p reach c self (.seq e1 e2) s1 s3 v2
    | branchTrue {self cond t e s1 s2 s3 vc vt} :
        Eval p reach c self cond s1 s2 vc →
        Eval p reach c self t s2 s3 vt →
        Eval p reach c self (.branch cond t e) s1 s3 vt
    | branchFalse {self cond t e s1 s2 s3 vc ve} :
        Eval p reach c self cond s1 s2 vc →
        Eval p reach c self e s2 s3 ve →
        Eval p reach c self (.branch cond t e) s1 s3 ve
    | loopDone {self cond b s1 s2 vc} :
        Eval p reach c self cond s1 s2 vc →
        Eval p reach c self (.loop cond b) s1 s2 .nil
    | loopStep {self cond b s1 s2 s3 s4 vc vb v} :
        Eval p reach c self cond s1 s2 vc →
        Eval p reach c self b s2 s3 vb →
        Eval p reach c self (.loop cond b) s3 s4 v →
        Eval p reach c self (.loop cond b) s1 s4 v
    | callRecv {self recv m args blk s1 s2 s3 s4 s5 rid rklass anc vs vb body v} :
        Eval p reach c self recv s1 s2 (.obj rid rklass) →
        EvalList p reach c self args s2 s3 vs →
        EvalOpt p reach c self blk s3 s4 vb →
        (s4.heap rid).map Obj.klass = some rklass →
        anc ∈ rklass :: s4.ancestors rklass →
        s4.methods anc m = some body →
        Eval p reach c rid body s4 s5 v →
        Eval p reach c self (.call (some recv) m args blk) s1 s5 v
    | callSelf {self m args blk s1 s2 s3 s4 o anc vs vb body v} :
        EvalList p reach c self args s1 s2 vs →
        EvalOpt p reach c self blk s2 s3 vb →
        s3.heap self = some o →
        anc ∈ o.klass :: s3.ancestors o.klass →
        s3.methods anc m = some body →
        Eval p reach c self body s3 s4 v →
        Eval p reach c self (.call none m args blk) s1 s4 v
    | mixin {self host mod s} :
        (host = c → reach c mod = true) →
        Eval p reach c self (.mixin host mod) s (s.addAncestor host mod) .nil
    | singletonDef {self target m body s} :
        Eval p reach c self (.singletonDef target m body) s (s.defineSingleton target m body) .nil
    | singletonCall {self target m args s1 s2 s3 classOid vs body v} :
        EvalList p reach c self args s1 s2 vs →
        s2.singletonMethods target m = some body →
        (s2.heap classOid).map Obj.klass ≠ some c →
        Eval p reach c classOid body s2 s3 v →
        Eval p reach c self (.singletonCall target m args) s1 s3 v
    | constAlias {self name target s} :
        Eval p reach c self (.constAlias name target) s (s.writeConst name target) .nil
    | aliasMethod {self target newName oldName s} :
        Eval p reach c self (.aliasMethod target newName oldName) s (s.copyMethod target newName oldName) .nil
    | havoc {self reason s1 s2 v} :
        Eval p reach c self (.havoc reason) s1 s2 v

  inductive EvalList (p : Program) (reach : Reach) (c : ClassId) :
      ObjId → List Expr → State → State → List Val → Prop where
    | nil {self s} :
        EvalList p reach c self [] s s []
    | cons {self e es s1 s2 s3 v vs} :
        Eval p reach c self e s1 s2 v →
        EvalList p reach c self es s2 s3 vs →
        EvalList p reach c self (e :: es) s1 s3 (v :: vs)

  inductive EvalOpt (p : Program) (reach : Reach) (c : ClassId) :
      ObjId → Option Expr → State → State → Val → Prop where
    | none {self s} :
        EvalOpt p reach c self none s s .nil
    | some {self e s1 s2 v} :
        Eval p reach c self e s1 s2 v →
        EvalOpt p reach c self (some e) s1 s2 v
end

/-- Hypothesis Γ: `exprTy` is sound for `Eval` on `p`. -/
def ExprTySound (p : Program) (reach : Reach) (c : ClassId) (exprTy : Expr → Option Ty) : Prop :=
  ∀ self e s1 s2 v t,
    Eval p reach c self e s1 s2 v →
    exprTy e = some t →
    v.hasTy t

/-- Non-havoc steps preserve each heap slot's class. -/
def HeapClassStable (s1 s2 : State) : Prop :=
  ∀ id, (s1.heap id).map Obj.klass = (s2.heap id).map Obj.klass

theorem HeapClassStable.refl (s : State) : HeapClassStable s s :=
  fun _ => rfl

theorem HeapClassStable.trans {s1 s2 s3 : State}
    (h1 : HeapClassStable s1 s2) (h2 : HeapClassStable s2 s3) :
    HeapClassStable s1 s3 :=
  fun id => (h1 id).trans (h2 id)

theorem writeIvar_heapClassStable (s : State) (oid : ObjId) (y : IvarName) (v : Val) :
    HeapClassStable s (s.writeIvar oid y v) := by
  intro id
  simp only [State.writeIvar]
  by_cases hid : id = oid
  · subst hid
    simp only [↓reduceIte]
    cases s.heap id <;> rfl
  · simp only [hid, ↓reduceIte]

/-- Writing `@y = v` on `oid` preserves `IvarInv p reach c x ts` whenever
either `oid` is not an instance of `c`, or `y ≠ x`, or `v ∈ ts`. -/
theorem writeIvar_preserves_inv {p : Program} {reach : Reach} {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State} {oid : ObjId} {y : IvarName} {v : Val}
    (hinv : IvarInv p reach c x ts s)
    (hv : (s.heap oid).map Obj.klass = some c → y = x → v.inUnion ts) :
    IvarInv p reach c x ts (s.writeIvar oid y v) := by
  refine ⟨?_, hinv.2.1, hinv.2.2.1, hinv.2.2.2⟩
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
        exact hv (by simp [hso]; exact hklass) rfl
      · simp only [hyx, ↓reduceIte]
        exact hinv.1 id o0 hso hklass
  · simp only [hid, ↓reduceIte] at ho
    exact hinv.1 id o ho hklass

/-- Program-level hypotheses:
1. Every method body in `p.classes` is havoc-free.
2. Every method body in a class/module `cls` with `reach c cls.name = true`
   has all its writes to `@x` typed in `ts`. -/
def ProgGood (p : Program) (reach : Reach) (exprTy : Expr → Option Ty) (c : ClassId) (x : IvarName) (ts : List Ty) : Prop :=
  (∀ cls ∈ p.classes, ∀ md ∈ cls.methods, md.body.hasHavoc = false) ∧
  (∀ cls ∈ p.classes, reach c cls.name = true → ∀ md ∈ cls.methods,
    ∀ rhs ∈ md.body.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)

/-- Either `self` is NOT an instance of `c` (so its `@x` writes never touch `c`),
or all `@x` writes in `e` have types in `ts`. -/
def WritesSafe (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (e : Expr) (s : State) : Prop :=
  (s.heap self).map Obj.klass ≠ some c ∨
  (∀ rhs ∈ e.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)

def ListWritesSafe (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (es : List Expr) (s : State) : Prop :=
  (s.heap self).map Obj.klass ≠ some c ∨
  (∀ rhs ∈ Expr.listWritesTo x es, ∃ t ∈ ts, exprTy rhs = some t)

def OptWritesSafe (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (oe : Option Expr) (s : State) : Prop :=
  (s.heap self).map Obj.klass ≠ some c ∨
  (∀ rhs ∈ Expr.optWritesTo x oe, ∃ t ∈ ts, exprTy rhs = some t)

mutual
  /-- Mutual soundness proof: any havoc-free expression (including reach-bounded
  ancestor dispatch, mixins, singleton defs & singleton dispatch, constant
  aliases, and method aliases) preserves `IvarInv p reach c x ts` and keeps
  heap object classes stable. -/
  theorem eval_preserves_inv {p : Program} {reach : Reach} {exprTy : Expr → Option Ty}
      {c : ClassId} {x : IvarName} {ts : List Ty}
      (hGamma : ExprTySound p reach c exprTy)
      (hprog : ProgGood p reach exprTy c x ts)
      {self : ObjId} {e : Expr} {s1 s2 : State} {v : Val}
      (heval : Eval p reach c self e s1 s2 v)
      (hnoHavoc : e.hasHavoc = false)
      (hsafe : WritesSafe c x ts exprTy self e s1)
      (hinv : IvarInv p reach c x ts s1) :
      IvarInv p reach c x ts s2 ∧ HeapClassStable s1 s2 := by
    match heval with
    | .lit _ => exact ⟨hinv, HeapClassStable.refl _⟩
    | .ivarRead _ => exact ⟨hinv, HeapClassStable.refl _⟩
    | .ivarWrite (x := y) (rhs := rhs) hevalRhs =>
      have hnoRhs : rhs.hasHavoc = false := hnoHavoc
      have hsafeRhs : WritesSafe c x ts exprTy self rhs s1 := by
        rcases hsafe with hnotc | hwrites
        · exact Or.inl hnotc
        · right
          intro r hr
          apply hwrites r
          simp only [Expr.writesTo]
          by_cases hyx : (y == x) = true <;> simp [hyx, hr]
      have ⟨hinv2, hstab⟩ := eval_preserves_inv hGamma hprog hevalRhs hnoRhs hsafeRhs hinv
      refine ⟨writeIvar_preserves_inv hinv2 ?_, hstab.trans (writeIvar_heapClassStable _ _ _ _)⟩
      intro hclass hyx
      subst hyx
      rcases hsafe with hnotc | hwrites
      · rw [← hstab self] at hclass
        exact absurd hclass hnotc
      · have hmem : rhs ∈ (Expr.ivarWrite y rhs).writesTo y := by simp [Expr.writesTo]
        obtain ⟨t, ht, hty⟩ := hwrites rhs hmem
        exact ⟨t, ht, hGamma _ rhs _ _ _ t hevalRhs hty⟩
    | .seq h1 h2 =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hsafe1 : WritesSafe c x ts exprTy self _ s1 :=
        hsafe.imp id (fun hw r hr => hw r (List.mem_append_left _ hr))
      have ⟨hinv2, hstab1⟩ := eval_preserves_inv hGamma hprog h1 hnoHavoc.1 hsafe1 hinv
      have hsafe2 : WritesSafe c x ts exprTy self _ _ :=
        hsafe.imp (fun h => by rw [← hstab1 self]; exact h) (fun hw r hr => hw r (List.mem_append_right _ hr))
      have ⟨hinv3, hstab2⟩ := eval_preserves_inv hGamma hprog h2 hnoHavoc.2 hsafe2 hinv2
      exact ⟨hinv3, hstab1.trans hstab2⟩
    | .branchTrue (cond := cond) (t := t) hc ht =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hsafec : WritesSafe c x ts exprTy self cond s1 :=
        hsafe.imp id (fun hw r hr => hw r (by simp [Expr.writesTo, hr]))
      have ⟨hinv2, hstab1⟩ := eval_preserves_inv hGamma hprog hc hnoHavoc.1.1 hsafec hinv
      have hsafet : WritesSafe c x ts exprTy self t _ :=
        hsafe.imp (fun h => by rw [← hstab1 self]; exact h) (fun hw r hr => hw r (by simp [Expr.writesTo, hr]))
      have ⟨hinv3, hstab2⟩ := eval_preserves_inv hGamma hprog ht hnoHavoc.1.2 hsafet hinv2
      exact ⟨hinv3, hstab1.trans hstab2⟩
    | .branchFalse (cond := cond) (e := e') hc he =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hsafec : WritesSafe c x ts exprTy self cond s1 :=
        hsafe.imp id (fun hw r hr => hw r (by simp [Expr.writesTo, hr]))
      have ⟨hinv2, hstab1⟩ := eval_preserves_inv hGamma hprog hc hnoHavoc.1.1 hsafec hinv
      have hsafee : WritesSafe c x ts exprTy self e' _ :=
        hsafe.imp (fun h => by rw [← hstab1 self]; exact h) (fun hw r hr => hw r (by simp [Expr.writesTo, hr]))
      have ⟨hinv3, hstab2⟩ := eval_preserves_inv hGamma hprog he hnoHavoc.2 hsafee hinv2
      exact ⟨hinv3, hstab1.trans hstab2⟩
    | .loopDone hc =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hsafec : WritesSafe c x ts exprTy self _ s1 :=
        hsafe.imp id (fun hw r hr => hw r (List.mem_append_left _ hr))
      exact eval_preserves_inv hGamma hprog hc hnoHavoc.1 hsafec hinv
    | .loopStep hc hb hl =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hsafec : WritesSafe c x ts exprTy self _ s1 :=
        hsafe.imp id (fun hw r hr => hw r (List.mem_append_left _ hr))
      have ⟨hinv2, hstab1⟩ := eval_preserves_inv hGamma hprog hc hnoHavoc.1 hsafec hinv
      have hsafeb : WritesSafe c x ts exprTy self _ _ :=
        hsafe.imp (fun h => by rw [← hstab1 self]; exact h) (fun hw r hr => hw r (List.mem_append_right _ hr))
      have ⟨hinv3, hstab2⟩ := eval_preserves_inv hGamma hprog hb hnoHavoc.2 hsafeb hinv2
      have hstab12 := hstab1.trans hstab2
      have hsafel : WritesSafe c x ts exprTy self _ _ :=
        hsafe.imp (fun h => by rw [← hstab12 self]; exact h) id
      have ⟨hinv4, hstab3⟩ := eval_preserves_inv hGamma hprog hl
        (by simp [Expr.hasHavoc, hnoHavoc.1, hnoHavoc.2]) hsafel hinv3
      exact ⟨hinv4, hstab12.trans hstab3⟩
    | .callRecv (recv := recv) (args := args) (blk := blk) (rid := rid) (rklass := rklass) (body := body) (s4 := s4) hrecv hargs hblk hrid hanc hmeth hbody =>
      unfold Expr.hasHavoc at hnoHavoc
      simp only [Bool.or_eq_false_iff] at hnoHavoc
      have hsaferecv : WritesSafe c x ts exprTy self recv s1 :=
        hsafe.imp id (fun hw r hr => hw r (by unfold Expr.writesTo Expr.optWritesTo; simp [hr]))
      have ⟨hinv2, hstab1⟩ := eval_preserves_inv hGamma hprog hrecv hnoHavoc.1.1 hsaferecv hinv
      have hsafeargs : ListWritesSafe c x ts exprTy self args _ :=
        hsafe.imp (fun h => by rw [← hstab1 self]; exact h) (fun hw r hr => hw r (by unfold Expr.writesTo; simp [hr]))
      have ⟨hinv3, hstab2⟩ := evalList_preserves_inv hGamma hprog hargs hnoHavoc.1.2 hsafeargs hinv2
      have hstab12 := hstab1.trans hstab2
      have hsafeblk : OptWritesSafe c x ts exprTy self blk _ :=
        hsafe.imp (fun h => by rw [← hstab12 self]; exact h) (fun hw r hr => hw r (by unfold Expr.writesTo; simp [hr]))
      have ⟨hinv4, hstab3⟩ := evalOpt_preserves_inv hGamma hprog hblk hnoHavoc.2 hsafeblk hinv3
      have hstab123 := hstab12.trans hstab3
      obtain ⟨cls, hcls, hclsName, md, hmd, hmdBody⟩ := hinv4.2.1 _ _ _ hmeth
      have hbodyNoHavoc : _ := hprog.1 cls hcls md hmd
      rw [hmdBody] at hbodyNoHavoc
      have hsafebody : WritesSafe c x ts exprTy rid body s4 := by
        by_cases hrc : rklass = c
        · subst hrc
          right
          have hreachAnc : reach rklass cls.name = true := by
            rw [hclsName]
            exact hinv4.2.2.1 _ hanc
          have hw := hprog.2 cls hcls hreachAnc md hmd
          rw [hmdBody] at hw
          exact hw
        · left
          rw [hrid]
          intro heq
          cases heq
          exact hrc rfl
      have ⟨hinv5, hstab4⟩ := eval_preserves_inv hGamma hprog hbody hbodyNoHavoc hsafebody hinv4
      exact ⟨hinv5, hstab123.trans hstab4⟩
    | .callSelf (args := args) (blk := blk) (o := o) (body := body) (s3 := s3) hargs hblk hself hanc hmeth hbody =>
      unfold Expr.hasHavoc at hnoHavoc
      simp only [Expr.optHasHavoc, Bool.false_or, Bool.or_eq_false_iff] at hnoHavoc
      have hsafeargs : ListWritesSafe c x ts exprTy self args s1 :=
        hsafe.imp id (fun hw r hr => hw r (by unfold Expr.writesTo; simp [hr]))
      have ⟨hinv2, hstab1⟩ := evalList_preserves_inv hGamma hprog hargs hnoHavoc.1 hsafeargs hinv
      have hsafeblk : OptWritesSafe c x ts exprTy self blk _ :=
        hsafe.imp (fun h => by rw [← hstab1 self]; exact h) (fun hw r hr => hw r (by unfold Expr.writesTo; simp [hr]))
      have ⟨hinv3, hstab2⟩ := evalOpt_preserves_inv hGamma hprog hblk hnoHavoc.2 hsafeblk hinv2
      have hstab12 := hstab1.trans hstab2
      obtain ⟨cls, hcls, hclsName, md, hmd, hmdBody⟩ := hinv3.2.1 _ _ _ hmeth
      have hbodyNoHavoc : _ := hprog.1 cls hcls md hmd
      rw [hmdBody] at hbodyNoHavoc
      have hsafebody : WritesSafe c x ts exprTy self body s3 := by
        by_cases hrc : o.klass = c
        · right
          have hreachAnc : reach c cls.name = true := by
            rw [hclsName]
            rw [hrc] at hanc
            exact hinv3.2.2.1 _ hanc
          have hw := hprog.2 cls hcls hreachAnc md hmd
          rw [hmdBody] at hw
          exact hw
        · left
          simp [hself, hrc]
      have ⟨hinv4, hstab3⟩ := eval_preserves_inv hGamma hprog hbody hbodyNoHavoc hsafebody hinv3
      exact ⟨hinv4, hstab12.trans hstab3⟩
    | .mixin (host := host) (mod := mod) hmod =>
      refine ⟨⟨hinv.1, hinv.2.1, ?_, hinv.2.2.2⟩, HeapClassStable.refl _⟩
      intro anc hanc
      simp only [State.addAncestor] at hanc
      by_cases hhc : c = host
      · subst hhc
        simp only [↓reduceIte, List.mem_cons] at hanc
        rcases hanc with rfl | rfl | hrest
        · exact hinv.2.2.1 _ (List.Mem.head _)
        · exact hmod rfl
        · exact hinv.2.2.1 anc (List.Mem.tail _ hrest)
      · simp only [hhc, ↓reduceIte] at hanc
        exact hinv.2.2.1 anc hanc
    | .singletonDef (target := target) (m := m) (body := body) =>
      refine ⟨⟨hinv.1, hinv.2.1, hinv.2.2.1, ?_⟩, HeapClassStable.refl _⟩
      intro k n b hb
      simp only [State.defineSingleton] at hb
      by_cases hkn : k = target ∧ n = m
      · simp [hkn] at hb
        subst hb
        exact hnoHavoc
      · simp only [hkn, ↓reduceIte] at hb
        exact hinv.2.2.2 k n b hb
    | .singletonCall hargs hmeth hnotc hbody =>
      unfold Expr.hasHavoc at hnoHavoc
      have hsafeargs : ListWritesSafe c x ts exprTy self _ s1 :=
        hsafe.imp id (fun hw r hr => hw r (by unfold Expr.writesTo; exact hr))
      have ⟨hinv2, hstab1⟩ := evalList_preserves_inv hGamma hprog hargs hnoHavoc hsafeargs hinv
      have hbodyNoHavoc := hinv2.2.2.2 _ _ _ hmeth
      have ⟨hinv3, hstab2⟩ := eval_preserves_inv hGamma hprog hbody hbodyNoHavoc (Or.inl hnotc) hinv2
      exact ⟨hinv3, hstab1.trans hstab2⟩
    | .constAlias => exact ⟨hinv, HeapClassStable.refl _⟩
    | .aliasMethod (target := target) (newName := newName) (oldName := oldName) =>
      refine ⟨⟨hinv.1, ?_, hinv.2.2.1, hinv.2.2.2⟩, HeapClassStable.refl _⟩
      intro k n b hb
      simp only [State.copyMethod] at hb
      by_cases hkn : k = target ∧ n = newName
      · simp only [hkn] at hb
        obtain ⟨hkt, _⟩ := hkn
        subst hkt
        exact hinv.2.1 k oldName b hb
      · simp only [hkn, ↓reduceIte] at hb
        exact hinv.2.1 k n b hb
    | .havoc => simp [Expr.hasHavoc] at hnoHavoc
  termination_by structural heval

  theorem evalList_preserves_inv {p : Program} {reach : Reach} {exprTy : Expr → Option Ty}
      {c : ClassId} {x : IvarName} {ts : List Ty}
      (hGamma : ExprTySound p reach c exprTy)
      (hprog : ProgGood p reach exprTy c x ts)
      {self : ObjId} {es : List Expr} {s1 s2 : State} {vs : List Val}
      (heval : EvalList p reach c self es s1 s2 vs)
      (hnoHavoc : Expr.listHasHavoc es = false)
      (hsafe : ListWritesSafe c x ts exprTy self es s1)
      (hinv : IvarInv p reach c x ts s1) :
      IvarInv p reach c x ts s2 ∧ HeapClassStable s1 s2 := by
    match heval with
    | .nil => exact ⟨hinv, HeapClassStable.refl _⟩
    | .cons h1 h2 =>
      simp only [Expr.listHasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hsafe1 : WritesSafe c x ts exprTy self _ s1 :=
        hsafe.imp id (fun hw r hr => hw r (List.mem_append_left _ hr))
      have ⟨hinv2, hstab1⟩ := eval_preserves_inv hGamma hprog h1 hnoHavoc.1 hsafe1 hinv
      have hsafe2 : ListWritesSafe c x ts exprTy self _ _ :=
        hsafe.imp (fun h => by rw [← hstab1 self]; exact h) (fun hw r hr => hw r (List.mem_append_right _ hr))
      have ⟨hinv3, hstab2⟩ := evalList_preserves_inv hGamma hprog h2 hnoHavoc.2 hsafe2 hinv2
      exact ⟨hinv3, hstab1.trans hstab2⟩
  termination_by structural heval

  theorem evalOpt_preserves_inv {p : Program} {reach : Reach} {exprTy : Expr → Option Ty}
      {c : ClassId} {x : IvarName} {ts : List Ty}
      (hGamma : ExprTySound p reach c exprTy)
      (hprog : ProgGood p reach exprTy c x ts)
      {self : ObjId} {oe : Option Expr} {s1 s2 : State} {v : Val}
      (heval : EvalOpt p reach c self oe s1 s2 v)
      (hnoHavoc : Expr.optHasHavoc oe = false)
      (hsafe : OptWritesSafe c x ts exprTy self oe s1)
      (hinv : IvarInv p reach c x ts s1) :
      IvarInv p reach c x ts s2 ∧ HeapClassStable s1 s2 := by
    match heval with
    | .none => exact ⟨hinv, HeapClassStable.refl _⟩
    | .some h => exact eval_preserves_inv hGamma hprog h hnoHavoc hsafe hinv
  termination_by structural heval
end

/-- Soundness of `inferIvarType`:
If `inferIvarType exprTy reach p c x = some ts`, then under the expression-typing
hypothesis Γ (`ExprTySound p reach c exprTy`), every top-level expression in `p`
(including reachability-bounded ancestor dispatch, mixins, singleton defs &
singleton dispatch, constant aliases, and method aliases) preserves
`IvarInv p reach c x ts`. -/
theorem inferIvarType_sound {p : Program} {reach : Reach} {exprTy : Expr → Option Ty}
    {c : ClassId} {x : IvarName} {ts : List Ty}
    (hGamma : ExprTySound p reach c exprTy)
    (hinfer : inferIvarType exprTy reach p c x = some ts)
    {e : Expr} (he : e ∈ p.topLevel)
    {self : ObjId} {s1 s2 : State} {v : Val}
    (heval : Eval p reach c self e s1 s2 v)
    (hinv : IvarInv p reach c x ts s1) :
    IvarInv p reach c x ts s2 := by
  simp only [inferIvarType] at hinfer
  cases hhavoc : p.hasHavoc with
  | true => simp [hhavoc] at hinfer
  | false =>
    simp [hhavoc] at hinfer
    cases hmap : mapOption exprTy (p.writesReachable reach c x) with
    | none => simp [hmap] at hinfer
    | some wts =>
      simp [hmap] at hinfer
      subst hinfer
      simp only [Program.hasHavoc, Bool.or_eq_false_iff, List.any_eq_false] at hhavoc
      have hnoHavoc : e.hasHavoc = false := by
        have := hhavoc.2 e he
        cases h : e.hasHavoc with
        | false => rfl
        | true => simp [h] at this
      have hprog : ProgGood p reach exprTy c x (Ty.nil :: wts) := by
        constructor
        · intro cls hcls md hmd
          have h1 := hhavoc.1 cls hcls
          simp only [List.any_eq_true, not_exists, not_and] at h1
          have h2 := h1 md hmd
          cases h : md.body.hasHavoc with
          | false => rfl
          | true => exact absurd h h2
        · intro cls hcls hreach md hmd rhs hrhs
          have hmemProg : rhs ∈ p.writesReachable reach c x := by
            simp only [Program.writesReachable, List.mem_append, List.mem_flatMap, List.mem_filter]
            exact Or.inl ⟨cls, ⟨hcls, hreach⟩, md, hmd, hrhs⟩
          obtain ⟨t, ht, hty⟩ := mapOption_mem hmap rhs hmemProg
          exact ⟨t, List.Mem.tail _ ht, hty⟩
      have hsafe : WritesSafe c x (Ty.nil :: wts) exprTy self e s1 := by
        right
        intro rhs hrhs
        have hmemProg : rhs ∈ p.writesReachable reach c x := by
          simp only [Program.writesReachable, List.mem_append, List.mem_flatMap]
          exact Or.inr ⟨e, he, hrhs⟩
        obtain ⟨t, ht, hty⟩ := mapOption_mem hmap rhs hmemProg
        exact ⟨t, List.Mem.tail _ ht, hty⟩
      exact (eval_preserves_inv hGamma hprog heval hnoHavoc hsafe hinv).1

/-- Havoc always forces `inferIvarType` to return `none` (`untyped`). -/
theorem havoc_refuses (exprTy : Expr → Option Ty) (reach : Reach) (p : Program)
    (c : ClassId) (x : IvarName) (h : p.hasHavoc = true) :
    inferIvarType exprTy reach p c x = none := by
  simp [inferIvarType, h]

/-- Havoc is needed: a program with `havoc` can write `"s"` into `@x` even when
all static writes are `::Integer`. -/
theorem havoc_can_break :
    let p : Program := { classes := [], topLevel := [.havoc "instance_variable_set"] }
    let reach : Reach := fun _ _ => true
    let s1 : State := {
      heap := fun id => if id = 0 then some { klass := "Box", ivars := fun _ => .int 1 } else none
      methods := fun _ _ => none
      singletonMethods := fun _ _ => none
      ancestors := fun _ => []
      consts := fun _ => none
    }
    let s2 : State := {
      heap := fun id => if id = 0 then some { klass := "Box", ivars := fun _ => .str "s" } else none
      methods := fun _ _ => none
      singletonMethods := fun _ _ => none
      ancestors := fun _ => []
      consts := fun _ => none
    }
    IvarInv p reach "Box" "@x" [.int] s1 ∧
    Eval p reach "Box" 0 (.havoc "instance_variable_set") s1 s2 .nil ∧
    ¬ IvarInv p reach "Box" "@x" [.int] s2 := by
  refine ⟨⟨?_, ?_, ?_, ?_⟩, Eval.havoc, ?_⟩
  · intro oid o ho hklass
    by_cases h0 : oid = 0
    · subst h0
      simp only [↓reduceIte, Option.some.injEq] at ho
      subst ho
      exact ⟨.int, List.Mem.head _, trivial⟩
    · simp [h0] at ho
  · intro owner m body h; cases h
  · intro anc _; rfl
  · intro k m body h; cases h
  · intro hinv
    have h := hinv.1 0 { klass := "Box", ivars := fun _ => .str "s" } (by simp) rfl
    rcases h with ⟨t, ht, hty⟩
    cases ht with
    | head => cases hty
    | tail _ hnil => cases hnil

end Sigfactory.CoreRuby

#print axioms Sigfactory.CoreRuby.inferIvarType_sound
#print axioms Sigfactory.CoreRuby.havoc_refuses
#print axioms Sigfactory.CoreRuby.havoc_can_break

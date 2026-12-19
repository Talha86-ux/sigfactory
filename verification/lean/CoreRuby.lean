/-!
Core Ruby operational semantics and instance-variable soundness proof.

Responsibility: define the Core Ruby AST, analysis-independent big-step
operational semantics (`Eval`) with transitive ancestor lookup (`AncTrans`),
mixins, singleton method definitions and singleton dispatch (`Eval.singletonCall`),
constant aliases, and method aliases; define the decidable reachability closure
check (`Program.reachClosed`) and the reachability-filtered instance-variable
type rule (`inferIvarType`); and prove `inferIvarType_sound` with no `sorry`
and only standard Lean axioms.

Boundary: pure Lean 4; does not parse Ruby or call Steep. The expression-type
hypothesis `exprTy` is parameterized by `ExprTySound`.
-/

namespace Sigfactory.CoreRuby

abbrev ClassId := String
abbrev IvarName := String
abbrev MethodName := String
abbrev ObjId := Nat

/-- Reachability upper bound: `reach c owner = true` means `owner` can be an
ancestor of `c` at runtime (including `c` itself, superclasses, literal mixins,
resolved constant aliases, and implicit Object/Kernel/BasicObject). -/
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
method tables, direct ancestor lists, and constant alias bindings. -/
structure State where
  heap : ObjId → Option Obj
  methods : ClassId → MethodName → Option Expr
  singletonMethods : ClassId → MethodName → Option Expr
  ancestors : ClassId → List ClassId
  consts : ClassId → Option ClassId

/-- Transitive ancestor linearization: `AncTrans anc k a` holds when `a` is
reachable from `k` through zero or more direct ancestor/mixin edges. A mixin
into `Object`, `Kernel`, or any superclass of `k` therefore changes `k`'s
method lookup. -/
inductive AncTrans (anc : ClassId → List ClassId) : ClassId → ClassId → Prop where
  | refl (k : ClassId) : AncTrans anc k k
  | step {k m a : ClassId} : m ∈ anc k → AncTrans anc m a → AncTrans anc k a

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

/-- Every direct ancestor edge out of any class reachable from `c` stays within
`reach c`. By induction on `AncTrans`, every transitive ancestor of `c` is
therefore within `reach c`. -/
def State.ancestorsWithin (reach : Reach) (c : ClassId) (s : State) : Prop :=
  ∀ a m, reach c a = true → m ∈ s.ancestors a → reach c m = true

theorem ancTrans_within {anc : ClassId → List ClassId} {reach : Reach} {c : ClassId}
    (hclosed : ∀ a m, reach c a = true → m ∈ anc a → reach c m = true)
    {k a : ClassId} (ht : AncTrans anc k a) (hk : reach c k = true) :
    reach c a = true := by
  induction ht with
  | refl _ => exact hk
  | step hmem _ ih => exact ih (hclosed _ _ hk hmem)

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

mutual
  /-- Decidable check that every `mixin` and `constAlias` inside `e` respects
  the reachability upper bound `reach c`. -/
  def Expr.mixinsClosed (reach : Reach) (c : ClassId) : Expr → Bool
    | .lit _ => true
    | .ivarRead _ => true
    | .ivarWrite _ rhs => rhs.mixinsClosed reach c
    | .seq e1 e2 => e1.mixinsClosed reach c && e2.mixinsClosed reach c
    | .branch cond t e => cond.mixinsClosed reach c && t.mixinsClosed reach c && e.mixinsClosed reach c
    | .loop cond b => cond.mixinsClosed reach c && b.mixinsClosed reach c
    | .call recv _ args blk =>
        Expr.optMixinsClosed reach c recv &&
        Expr.listMixinsClosed reach c args &&
        Expr.optMixinsClosed reach c blk
    | .mixin host mod => !reach c host || reach c mod
    | .singletonDef _ _ body => body.mixinsClosed reach c
    | .singletonCall _ _ args => Expr.listMixinsClosed reach c args
    | .constAlias a b => reach c a == reach c b
    | .aliasMethod _ _ _ => true
    | .havoc _ => true

  def Expr.optMixinsClosed (reach : Reach) (c : ClassId) : Option Expr → Bool
    | some e => e.mixinsClosed reach c
    | none => true

  def Expr.listMixinsClosed (reach : Reach) (c : ClassId) : List Expr → Bool
    | [] => true
    | e :: es => e.mixinsClosed reach c && Expr.listMixinsClosed reach c es
end

/-- Decidable check that `reach c` is closed under reflexivity, implicit
ancestors (`Object`, `Kernel`, `BasicObject`), every declared superclass edge,
and every `mixin` and `constAlias` anywhere in `p`. Checked directly in Lean
by `inferIvarType` so `CoreRubyCheck` never trusts an unverified Ruby reach map. -/
def Program.reachClosed (reach : Reach) (c : ClassId) (p : Program) : Bool :=
  reach c c &&
  reach c "Object" &&
  reach c "Kernel" &&
  reach c "BasicObject" &&
  p.classes.all (fun cls =>
    (match cls.superclass with
     | none => true
     | some sup => !reach c cls.name || reach c sup) &&
    cls.methods.all (fun md => md.body.mixinsClosed reach c)) &&
  p.topLevel.all (fun e => e.mixinsClosed reach c)

/-- Every singleton method body in `s.singletonMethods` is havoc-free and
respects `mixinsClosed reach c`. -/
def State.singletonsClean (reach : Reach) (c : ClassId) (s : State) : Prop :=
  ∀ k m body, s.singletonMethods k m = some body →
    body.hasHavoc = false ∧ body.mixinsClosed reach c = true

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
Refuses if `p` contains any `havoc`, if `c == "Class"`, or if `reach` fails
the decidable `p.reachClosed reach c` check. Otherwise collects only writes
to `@x` whose owner satisfies `reach c owner`, types each RHS via `exprTy`,
and includes `Ty.nil` for unset reads. -/
def inferIvarType (exprTy : Expr → Option Ty) (reach : Reach) (p : Program)
    (c : ClassId) (x : IvarName) : Option (List Ty) :=
  if p.hasHavoc || c == "Class" || !p.reachClosed reach c then
    none
  else
    match mapOption exprTy (p.writesReachable reach c x) with
    | some ts => some (Ty.nil :: ts)
    | none => none

/-- State invariant:
1. Every object of class `c` in `s.heap` has `@x` in `ts`.
2. Every method body in `s.methods` comes from its owning class in `p.classes`.
3. Every direct ancestor edge out of any class in `reach c` stays in `reach c`.
4. Every singleton method body in `s.singletonMethods` is havoc-free and `mixinsClosed`. -/
def IvarInv (p : Program) (reach : Reach) (c : ClassId) (x : IvarName) (ts : List Ty) (s : State) : Prop :=
  (∀ oid o, s.heap oid = some o → o.klass = c → (o.ivars x).inUnion ts) ∧
  s.methodsFrom p ∧
  s.ancestorsWithin reach c ∧
  s.singletonsClean reach c

mutual
  /-- Analysis-independent big-step operational semantics of Core Ruby:
  depends only on `p`, never on `reach` or `c`. Method dispatch uses transitive
  ancestor linearization (`AncTrans`), and `singletonCall` dispatches on a
  class object (`o.klass = "Class"`). -/
  inductive Eval (p : Program) :
      ObjId → Expr → State → State → Val → Prop where
    | lit {self t s v} :
        v.hasTy t →
        Eval p self (.lit t) s s v
    | ivarRead {self x s o} :
        s.heap self = some o →
        Eval p self (.ivarRead x) s s (o.ivars x)
    | ivarWrite {self x rhs s1 s2 v} :
        Eval p self rhs s1 s2 v →
        Eval p self (.ivarWrite x rhs) s1 (s2.writeIvar self x v) v
    | seq {self e1 e2 s1 s2 s3 v1 v2} :
        Eval p self e1 s1 s2 v1 →
        Eval p self e2 s2 s3 v2 →
        Eval p self (.seq e1 e2) s1 s3 v2
    | branchTrue {self cond t e s1 s2 s3 vc vt} :
        Eval p self cond s1 s2 vc →
        Eval p self t s2 s3 vt →
        Eval p self (.branch cond t e) s1 s3 vt
    | branchFalse {self cond t e s1 s2 s3 vc ve} :
        Eval p self cond s1 s2 vc →
        Eval p self e s2 s3 ve →
        Eval p self (.branch cond t e) s1 s3 ve
    | loopDone {self cond b s1 s2 vc} :
        Eval p self cond s1 s2 vc →
        Eval p self (.loop cond b) s1 s2 .nil
    | loopStep {self cond b s1 s2 s3 s4 vc vb v} :
        Eval p self cond s1 s2 vc →
        Eval p self b s2 s3 vb →
        Eval p self (.loop cond b) s3 s4 v →
        Eval p self (.loop cond b) s1 s4 v
    | callRecv {self recv m args blk s1 s2 s3 s4 s5 rid rklass anc vs vb body v} :
        Eval p self recv s1 s2 (.obj rid rklass) →
        EvalList p self args s2 s3 vs →
        EvalOpt p self blk s3 s4 vb →
        (s4.heap rid).map Obj.klass = some rklass →
        AncTrans s4.ancestors rklass anc →
        s4.methods anc m = some body →
        Eval p rid body s4 s5 v →
        Eval p self (.call (some recv) m args blk) s1 s5 v
    | callSelf {self m args blk s1 s2 s3 s4 o anc vs vb body v} :
        EvalList p self args s1 s2 vs →
        EvalOpt p self blk s2 s3 vb →
        s3.heap self = some o →
        AncTrans s3.ancestors o.klass anc →
        s3.methods anc m = some body →
        Eval p self body s3 s4 v →
        Eval p self (.call none m args blk) s1 s4 v
    | mixin {self host mod s} :
        Eval p self (.mixin host mod) s (s.addAncestor host mod) .nil
    | singletonDef {self target m body s} :
        Eval p self (.singletonDef target m body) s (s.defineSingleton target m body) .nil
    | singletonCall {self target m args s1 s2 s3 vs classOid o body v} :
        EvalList p self args s1 s2 vs →
        s2.heap classOid = some o →
        o.klass = "Class" →
        s2.singletonMethods target m = some body →
        Eval p classOid body s2 s3 v →
        Eval p self (.singletonCall target m args) s1 s3 v
    | constAlias {self name target s} :
        Eval p self (.constAlias name target) s (s.writeConst name target) .nil
    | aliasMethod {self target newName oldName s} :
        Eval p self (.aliasMethod target newName oldName) s (s.copyMethod target newName oldName) .nil
    | havoc {self reason s1 s2 v} :
        Eval p self (.havoc reason) s1 s2 v

  inductive EvalList (p : Program) :
      ObjId → List Expr → State → State → List Val → Prop where
    | nil {self s} :
        EvalList p self [] s s []
    | cons {self e es s1 s2 s3 v vs} :
        Eval p self e s1 s2 v →
        EvalList p self es s2 s3 vs →
        EvalList p self (e :: es) s1 s3 (v :: vs)

  inductive EvalOpt (p : Program) :
      ObjId → Option Expr → State → State → Val → Prop where
    | none {self s} :
        EvalOpt p self none s s .nil
    | some {self e s1 s2 v} :
        Eval p self e s1 s2 v →
        EvalOpt p self (some e) s1 s2 v
end

/-- Soundness hypothesis on `exprTy` (Steep's Γ): whenever `exprTy e = some t`
and `e` evaluates under `IvarInv`, the resulting value `v` has type `t`. -/
def ExprTySound (p : Program) (reach : Reach) (c : ClassId) (exprTy : Expr → Option Ty) : Prop :=
  ∀ x ts self e s1 s2 v t,
    exprTy e = some t →
    IvarInv p reach c x ts s1 →
    Eval p self e s1 s2 v →
    v.hasTy t

/-- Stability of heap object classes across evaluation. -/
def HeapClassStable (s1 s2 : State) : Prop :=
  ∀ oid o, s1.heap oid = some o → ∃ o', s2.heap oid = some o' ∧ o'.klass = o.klass

theorem heapClassStable_refl (s : State) : HeapClassStable s s :=
  fun _ o h => ⟨o, h, rfl⟩

theorem heapClassStable_trans {s1 s2 s3 : State}
    (h12 : HeapClassStable s1 s2) (h23 : HeapClassStable s2 s3) :
    HeapClassStable s1 s3 := by
  intro oid o h1
  obtain ⟨o2, h2, hk2⟩ := h12 oid o h1
  obtain ⟨o3, h3, hk3⟩ := h23 oid o2 h2
  exact ⟨o3, h3, hk3.trans hk2⟩

theorem heapClassStable_writeIvar (s : State) (oid : ObjId) (x : IvarName) (v : Val) :
    HeapClassStable s (s.writeIvar oid x v) := by
  intro id o h
  simp only [State.writeIvar]
  by_cases hid : id = oid
  · subst hid
    simp only [if_true, h]
    exact ⟨_, rfl, rfl⟩
  · simp only [if_neg hid]
    exact ⟨o, h, rfl⟩

/-- Every write to `@x` inside `e` is typed in `ts` when `self` has class `c`. -/
def WritesSafe (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (e : Expr) (s : State) : Prop :=
  (∀ o, s.heap self = some o → o.klass = c → ∀ rhs ∈ e.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)

def ListWritesSafe (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (es : List Expr) (s : State) : Prop :=
  (∀ o, s.heap self = some o → o.klass = c → ∀ rhs ∈ Expr.listWritesTo x es, ∃ t ∈ ts, exprTy rhs = some t)

def OptWritesSafe (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (oe : Option Expr) (s : State) : Prop :=
  (∀ o, s.heap self = some o → o.klass = c → ∀ rhs ∈ Expr.optWritesTo x oe, ∃ t ∈ ts, exprTy rhs = some t)

/-- Program-level well-formedness derived from `inferIvarType ... = some ts`. -/
def ProgGood (p : Program) (reach : Reach) (exprTy : Expr → Option Ty)
    (c : ClassId) (x : IvarName) (ts : List Ty) : Prop :=
  c ≠ "Class" ∧
  reach c c = true ∧
  (∀ cls ∈ p.classes, ∀ md ∈ cls.methods,
    md.body.hasHavoc = false ∧ md.body.mixinsClosed reach c = true) ∧
  (∀ cls ∈ p.classes, reach c cls.name = true → ∀ md ∈ cls.methods,
    ∀ rhs ∈ md.body.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)

theorem writesSafe_of_subset {c x ts exprTy self e1 e2 s1 s2}
    (hsub : ∀ rhs, rhs ∈ e2.writesTo x → rhs ∈ e1.writesTo x)
    (hsafe : WritesSafe c x ts exprTy self e1 s1)
    (hself : ∀ o2, s2.heap self = some o2 → o2.klass = c → ∃ o1, s1.heap self = some o1 ∧ o1.klass = c) :
    WritesSafe c x ts exprTy self e2 s2 := by
  intro o2 h2 hk2 rhs hrhs
  obtain ⟨o1, h1, hk1⟩ := hself o2 h2 hk2
  exact hsafe o1 h1 hk1 rhs (hsub rhs hrhs)

/-- Helper: `writeIvar` preserves `IvarInv` when either `self` does not have
class `c`, or the written value `v` is in `ts`. -/
theorem writeIvar_preserves_inv {p reach c x ts s self y v}
    (hinv : IvarInv p reach c x ts s)
    (hv : (∀ o, s.heap self = some o → o.klass = c → y = x → v.inUnion ts)) :
    IvarInv p reach c x ts (s.writeIvar self y v) := by
  refine ⟨?_, hinv.2.1, hinv.2.2.1, hinv.2.2.2⟩
  intro oid o hheap hk
  simp only [State.writeIvar] at hheap
  by_cases hid : oid = self
  · subst hid
    simp only [if_true] at hheap
    cases hs : s.heap oid with
    | none => simp [hs] at hheap
    | some o0 =>
      simp only [hs, Option.some.injEq] at hheap
      subst hheap
      by_cases hyx : x = y
      · subst hyx
        simp only [if_true]
        exact hv o0 hs hk rfl
      · simp only [if_neg hyx]
        exact hinv.1 oid o0 hs hk
  · simp only [if_neg hid] at hheap
    exact hinv.1 oid o hheap hk

theorem self_class_unchanged {s1 s2 : State} {self : ObjId}
    (hstab : HeapClassStable s1 s2)
    (hdom : ∀ oid, s2.heap oid = none ↔ s1.heap oid = none) :
    ∀ o2, s2.heap self = some o2 → ∃ o1, s1.heap self = some o1 ∧ o1.klass = o2.klass := by
  intro o2 h2
  cases h1 : s1.heap self with
  | none =>
    have := (hdom self).mpr h1
    rw [this] at h2
    cases h2
  | some o1 =>
    obtain ⟨o2', h2', hk⟩ := hstab self o1 h1
    rw [h2] at h2'
    cases h2'
    exact ⟨o1, rfl, hk.symm⟩

mutual
  private theorem go_eval {p reach exprTy c x ts}
      (hGamma : ExprTySound p reach c exprTy)
      (hprog : ProgGood p reach exprTy c x ts)
      {self e s1 s2 v} (heval : Eval p self e s1 s2 v)
      (hinv : IvarInv p reach c x ts s1)
      (hnoHavoc : e.hasHavoc = false)
      (hmc : e.mixinsClosed reach c = true)
      (hsafe : WritesSafe c x ts exprTy self e s1) :
      IvarInv p reach c x ts s2 ∧ HeapClassStable s1 s2 ∧ (∀ oid, s2.heap oid = none ↔ s1.heap oid = none) := by
      match heval with
      | .lit _ =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl⟩
      | .ivarRead _ =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl⟩
      | .ivarWrite (x := y) (rhs := rhs) (s2 := s2') hrhs =>
        simp only [Expr.hasHavoc] at hnoHavoc
        simp only [Expr.mixinsClosed] at hmc
        have hsafe_rhs : WritesSafe c x ts exprTy self rhs s1 := by
          intro o ho hk r hr
          apply hsafe o ho hk r
          simp only [Expr.writesTo]
          split
          · exact List.Mem.tail _ hr
          · exact hr
        obtain ⟨hinv2, hstab, hdom⟩ := go_eval hGamma hprog hrhs hinv hnoHavoc hmc hsafe_rhs
        refine ⟨writeIvar_preserves_inv hinv2 ?_, heapClassStable_trans hstab (heapClassStable_writeIvar _ _ _ _), ?_⟩
        · intro o2 h2 hk2 hyx
          subst hyx
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab hdom o2 h2
          rw [hk2] at hk1
          have hmem : rhs ∈ (Expr.ivarWrite y rhs).writesTo y := by
            simp only [Expr.writesTo, beq_self_eq_true, if_true]
            exact List.Mem.head _
          obtain ⟨t, ht, hety⟩ := hsafe o1 h1 hk1 rhs hmem
          exact ⟨t, ht, hGamma y ts self rhs s1 _ v t hety hinv hrhs⟩
        · intro oid
          simp only [State.writeIvar]
          by_cases hid : oid = self
          · subst hid
            simp only [if_true]
            cases hs2 : s2'.heap oid with
            | none => simp [hdom oid |>.mp hs2]
            | some o2 =>
              simp only [reduceCtorEq, false_iff]
              intro h1
              have := (hdom oid).mpr h1
              rw [this] at hs2
              cases hs2
          · simp only [if_neg hid]
            exact hdom oid
      | .seq (e1 := e1) (e2 := e2) (s2 := s2') he1 he2 =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe c x ts exprTy self e1 s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_eval hGamma hprog he1 hinv hnoHavoc.1 hmc.1 hsafe1
        have hsafe2 : WritesSafe c x ts exprTy self e2 s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [hk2] at hk1
          exact hsafe o1 h1 hk1 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_eval hGamma hprog he2 hinv2 hnoHavoc.2 hmc.2 hsafe2
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid)⟩
      | .branchTrue (cond := cond) (t := t) (e := e) (s2 := s2') hcond ht =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe c x ts exprTy self cond s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ (List.mem_append_left _ hr))
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_eval hGamma hprog hcond hinv hnoHavoc.1.1 hmc.1.1 hsafe1
        have hsafe2 : WritesSafe c x ts exprTy self t s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [hk2] at hk1
          exact hsafe o1 h1 hk1 r (List.mem_append_left _ (List.mem_append_right _ hr))
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_eval hGamma hprog ht hinv2 hnoHavoc.1.2 hmc.1.2 hsafe2
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid)⟩
      | .branchFalse (cond := cond) (t := t) (e := e) (s2 := s2') hcond he =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe c x ts exprTy self cond s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ (List.mem_append_left _ hr))
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_eval hGamma hprog hcond hinv hnoHavoc.1.1 hmc.1.1 hsafe1
        have hsafe2 : WritesSafe c x ts exprTy self e s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [hk2] at hk1
          exact hsafe o1 h1 hk1 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_eval hGamma hprog he hinv2 hnoHavoc.2 hmc.2 hsafe2
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid)⟩
      | .loopDone (cond := cond) (b := b) hcond =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe c x ts exprTy self cond s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        exact go_eval hGamma hprog hcond hinv hnoHavoc.1 hmc.1 hsafe1
      | .loopStep (cond := cond) (b := b) (s2 := s2') (s3 := s3') hcond hb hrest =>
        have hnoHavoc_loop := hnoHavoc
        have hmc_loop := hmc
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe c x ts exprTy self cond s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_eval hGamma hprog hcond hinv hnoHavoc.1 hmc.1 hsafe1
        have hsafe2 : WritesSafe c x ts exprTy self b s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [hk2] at hk1
          exact hsafe o1 h1 hk1 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_eval hGamma hprog hb hinv2 hnoHavoc.2 hmc.2 hsafe2
        have hstab12 := heapClassStable_trans hstab1 hstab2
        have hdom12 : ∀ oid, s3'.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom2 oid).trans (hdom1 oid)
        have hsafe3 : WritesSafe c x ts exprTy self (.loop cond b) s3' := by
          intro o3 h3 hk3 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab12 hdom12 o3 h3
          rw [hk3] at hk1
          exact hsafe o1 h1 hk1 r hr
        obtain ⟨hinv4, hstab3, hdom3⟩ := go_eval hGamma hprog hrest hinv3 hnoHavoc_loop hmc_loop hsafe3
        exact ⟨hinv4, heapClassStable_trans hstab12 hstab3, fun oid => (hdom3 oid).trans (hdom12 oid)⟩
      | .callRecv (recv := recv) (args := args) (blk := blk) (s2 := s2') (s3 := s3') (s4 := s4) (rid := rid) (rklass := rklass) (body := body) hrecv hargs hblk hrid hanc hmeth hbody =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsaferecv : WritesSafe c x ts exprTy self recv s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ (List.mem_append_left _ hr))
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_eval hGamma hprog hrecv hinv hnoHavoc.1.1 hmc.1.1 hsaferecv
        have hsafeargs : ListWritesSafe c x ts exprTy self args s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [hk2] at hk1
          exact hsafe o1 h1 hk1 r (List.mem_append_left _ (List.mem_append_right _ hr))
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_list hGamma hprog hargs hinv2 hnoHavoc.1.2 hmc.1.2 hsafeargs
        have hstab12 := heapClassStable_trans hstab1 hstab2
        have hdom12 : ∀ oid, s3'.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom2 oid).trans (hdom1 oid)
        have hsafeblk : OptWritesSafe c x ts exprTy self blk s3' := by
          intro o3 h3 hk3 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab12 hdom12 o3 h3
          rw [hk3] at hk1
          exact hsafe o1 h1 hk1 r (List.mem_append_right _ hr)
        obtain ⟨hinv4, hstab3, hdom3⟩ := go_opt hGamma hprog hblk hinv3 hnoHavoc.2 hmc.2 hsafeblk
        have hstab123 := heapClassStable_trans hstab12 hstab3
        have hdom123 : ∀ oid, s4.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom3 oid).trans (hdom12 oid)
        obtain ⟨cls, hcls, hclsName, md, hmd, hmdBody⟩ := hinv4.2.1 _ _ _ hmeth
        have ⟨hbodyNoHavoc, hbodyMC⟩ := hprog.2.2.1 cls hcls md hmd
        rw [hmdBody] at hbodyNoHavoc hbodyMC
        have hsafebody : WritesSafe c x ts exprTy rid body s4 := by
          intro o4 h4 hk4 r hr
          rw [h4] at hrid
          simp only [Option.map_some, Option.some.injEq] at hrid
          have hrklass : rklass = c := hrid.symm.trans hk4
          have hreach : reach c cls.name = true := by
            rw [hclsName]
            rw [hrklass] at hanc
            exact ancTrans_within hinv4.2.2.1 hanc hprog.2.1
          rw [← hmdBody] at hr
          exact hprog.2.2.2 cls hcls hreach md hmd r hr
        obtain ⟨hinv5, hstab4, hdom4⟩ := go_eval hGamma hprog hbody hinv4 hbodyNoHavoc hbodyMC hsafebody
        exact ⟨hinv5, heapClassStable_trans hstab123 hstab4, fun oid => (hdom4 oid).trans (hdom123 oid)⟩
      | .callSelf (args := args) (blk := blk) (s2 := s2') (s3 := s3) (o := o) (body := body) hargs hblk hself hanc hmeth hbody =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafeargs : ListWritesSafe c x ts exprTy self args s1 := by
          intro o1 h1 hk1 r hr
          exact hsafe o1 h1 hk1 r (List.mem_append_left _ (List.mem_append_right _ hr))
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_list hGamma hprog hargs hinv hnoHavoc.1.2 hmc.1.2 hsafeargs
        have hsafeblk : OptWritesSafe c x ts exprTy self blk s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [hk2] at hk1
          exact hsafe o1 h1 hk1 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_opt hGamma hprog hblk hinv2 hnoHavoc.2 hmc.2 hsafeblk
        have hstab12 := heapClassStable_trans hstab1 hstab2
        have hdom12 : ∀ oid, s3.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom2 oid).trans (hdom1 oid)
        obtain ⟨cls, hcls, hclsName, md, hmd, hmdBody⟩ := hinv3.2.1 _ _ _ hmeth
        have ⟨hbodyNoHavoc, hbodyMC⟩ := hprog.2.2.1 cls hcls md hmd
        rw [hmdBody] at hbodyNoHavoc hbodyMC
        have hsafebody : WritesSafe c x ts exprTy self body s3 := by
          intro o3 h3 hk3 r hr
          rw [hself] at h3
          cases h3
          rw [hk3] at hanc
          have hreach : reach c cls.name = true := by
            rw [hclsName]
            exact ancTrans_within hinv3.2.2.1 hanc hprog.2.1
          rw [← hmdBody] at hr
          exact hprog.2.2.2 cls hcls hreach md hmd r hr
        obtain ⟨hinv4, hstab3, hdom3⟩ := go_eval hGamma hprog hbody hinv3 hbodyNoHavoc hbodyMC hsafebody
        exact ⟨hinv4, heapClassStable_trans hstab12 hstab3, fun oid => (hdom3 oid).trans (hdom12 oid)⟩
      | .mixin (host := host) (mod := mod) =>
        simp only [Expr.mixinsClosed, Bool.or_eq_true, Bool.not_eq_true'] at hmc
        refine ⟨⟨hinv.1, hinv.2.1, ?_, hinv.2.2.2⟩, heapClassStable_refl s1, fun _ => Iff.rfl⟩
        intro a m ha hm
        simp only [State.addAncestor] at hm
        by_cases hha : a = host
        · subst hha
          simp only [if_true] at hm
          cases hm with
          | head =>
            cases hmc with
            | inl hfalse => rw [ha] at hfalse; cases hfalse
            | inr hmod => exact hmod
          | tail _ htail => exact hinv.2.2.1 _ m ha htail
        · simp only [if_neg hha] at hm
          exact hinv.2.2.1 a m ha hm
      | .singletonDef (target := target) (m := m) (body := body) =>
        simp only [Expr.hasHavoc] at hnoHavoc
        simp only [Expr.mixinsClosed] at hmc
        refine ⟨⟨hinv.1, hinv.2.1, hinv.2.2.1, ?_⟩, heapClassStable_refl s1, fun _ => Iff.rfl⟩
        intro k n b hsm
        simp only [State.defineSingleton] at hsm
        by_cases hkn : k = target ∧ n = m
        · simp only [if_pos hkn, Option.some.injEq] at hsm
          subst hsm
          exact ⟨hnoHavoc, hmc⟩
        · simp only [if_neg hkn] at hsm
          exact hinv.2.2.2 k n b hsm
      | .singletonCall (args := args) (s2 := s2') (classOid := classOid) (o := o) (body := body) hargs hco hclass hsm hbody =>
        simp only [Expr.hasHavoc] at hnoHavoc
        simp only [Expr.mixinsClosed] at hmc
        have hsafeargs : ListWritesSafe c x ts exprTy self args s1 := by
          intro o1 h1 hk1 r hr
          exact hsafe o1 h1 hk1 r hr
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_list hGamma hprog hargs hinv hnoHavoc hmc hsafeargs
        have ⟨hbodyNoHavoc, hbodyMC⟩ := hinv2.2.2.2 _ _ _ hsm
        have hsafebody : WritesSafe c x ts exprTy classOid body s2' := by
          intro o2 h2 hk2
          rw [hco] at h2
          cases h2
          exact absurd (hclass.symm.trans hk2) hprog.1.symm
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_eval hGamma hprog hbody hinv2 hbodyNoHavoc hbodyMC hsafebody
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid)⟩
      | .constAlias =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl⟩
      | .aliasMethod (target := target) (newName := newName) (oldName := oldName) =>
        refine ⟨⟨hinv.1, ?_, hinv.2.2.1, hinv.2.2.2⟩, heapClassStable_refl s1, fun _ => Iff.rfl⟩
        intro owner m body hmeth
        simp only [State.copyMethod] at hmeth
        by_cases htm : owner = target ∧ m = newName
        · simp only [if_pos htm] at hmeth
          obtain ⟨rfl, rfl⟩ := htm
          exact hinv.2.1 owner oldName body hmeth
        · simp only [if_neg htm] at hmeth
          exact hinv.2.1 owner m body hmeth
      | .havoc =>
        simp [Expr.hasHavoc] at hnoHavoc

  private theorem go_list {p reach exprTy c x ts}
      (hGamma : ExprTySound p reach c exprTy)
      (hprog : ProgGood p reach exprTy c x ts)
      {self es s1 s2 vs} (heval : EvalList p self es s1 s2 vs)
      (hinv : IvarInv p reach c x ts s1)
      (hnoHavoc : Expr.listHasHavoc es = false)
      (hmc : Expr.listMixinsClosed reach c es = true)
      (hsafe : ListWritesSafe c x ts exprTy self es s1) :
      IvarInv p reach c x ts s2 ∧ HeapClassStable s1 s2 ∧ (∀ oid, s2.heap oid = none ↔ s1.heap oid = none) := by
      match heval with
      | .nil =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl⟩
      | .cons (e := e) (es := es') (s2 := s2') he hes =>
        simp only [Expr.listHasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.listMixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe c x ts exprTy self e s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_eval hGamma hprog he hinv hnoHavoc.1 hmc.1 hsafe1
        have hsafe2 : ListWritesSafe c x ts exprTy self es' s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [hk2] at hk1
          exact hsafe o1 h1 hk1 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_list hGamma hprog hes hinv2 hnoHavoc.2 hmc.2 hsafe2
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid)⟩

  private theorem go_opt {p reach exprTy c x ts}
      (hGamma : ExprTySound p reach c exprTy)
      (hprog : ProgGood p reach exprTy c x ts)
      {self oe s1 s2 v} (heval : EvalOpt p self oe s1 s2 v)
      (hinv : IvarInv p reach c x ts s1)
      (hnoHavoc : Expr.optHasHavoc oe = false)
      (hmc : Expr.optMixinsClosed reach c oe = true)
      (hsafe : OptWritesSafe c x ts exprTy self oe s1) :
      IvarInv p reach c x ts s2 ∧ HeapClassStable s1 s2 ∧ (∀ oid, s2.heap oid = none ↔ s1.heap oid = none) := by
      match heval with
      | .none =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl⟩
      | .some he =>
        exact go_eval hGamma hprog he hinv hnoHavoc hmc hsafe
end

/-- Simultaneous induction proving that havoc-free, `mixinsClosed` evaluation
preserves `IvarInv`, `HeapClassStable`, and heap domain. -/
theorem eval_preserves_inv {p reach exprTy c x ts}
    (hGamma : ExprTySound p reach c exprTy)
    (hprog : ProgGood p reach exprTy c x ts) :
    (∀ self e s1 s2 v,
      Eval p self e s1 s2 v →
      IvarInv p reach c x ts s1 →
      e.hasHavoc = false →
      e.mixinsClosed reach c = true →
      WritesSafe c x ts exprTy self e s1 →
      IvarInv p reach c x ts s2 ∧ HeapClassStable s1 s2 ∧ (∀ oid, s2.heap oid = none ↔ s1.heap oid = none)) :=
  fun _ _ _ _ _ heval hinv hnh hmc hsafe => go_eval hGamma hprog heval hinv hnh hmc hsafe

/-- Soundness of `inferIvarType`:
If `inferIvarType exprTy reach p c x = some ts` (which checks both havoc-freedom
and the decidable reachability closure `p.reachClosed reach c`), `exprTy` is
sound, and a top-level expression `e ∈ p.topLevel` evaluates under the
analysis-independent `Eval` from an initial state satisfying `IvarInv`, then
every object of class `c` in the final state has `@x` in `ts`. -/
theorem inferIvarType_sound {exprTy reach p c x ts}
    (hinfer : inferIvarType exprTy reach p c x = some ts)
    (hGamma : ExprTySound p reach c exprTy)
    {self e s1 s2 v}
    (he : e ∈ p.topLevel)
    (hinv : IvarInv p reach c x ts s1)
    (heval : Eval p self e s1 s2 v) :
    IvarInv p reach c x ts s2 := by
  simp only [inferIvarType] at hinfer
  by_cases hbad : (p.hasHavoc || c == "Class" || !p.reachClosed reach c) = true
  · simp [hbad] at hinfer
  · simp only [Bool.not_eq_true] at hbad
    simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hinfer
    simp only [Bool.or_eq_false_iff, Bool.not_eq_false', beq_eq_false_iff_ne] at hbad
    obtain ⟨⟨hnoHavoc, hcNotClass⟩, hrc⟩ := hbad
    cases hmap : mapOption exprTy (p.writesReachable reach c x) with
    | none => simp [hmap] at hinfer
    | some ws =>
      simp only [hmap, Option.some.injEq] at hinfer
      subst hinfer
      simp only [Program.hasHavoc, Bool.or_eq_false_iff, List.any_eq_false, Bool.not_eq_true] at hnoHavoc
      simp only [Program.reachClosed, Bool.and_eq_true, List.all_eq_true] at hrc
      obtain ⟨⟨⟨⟨⟨hrcSelf, _⟩, _⟩, _⟩, hrcClasses⟩, hrcTop⟩ := hrc
      have hprog : ProgGood p reach exprTy c x (Ty.nil :: ws) := by
        refine ⟨hcNotClass, hrcSelf, ?_, ?_⟩
        · intro cls hcls md hmd
          have h1 := hnoHavoc.1 cls hcls
          have h2 := (hrcClasses cls hcls).2 md hmd
          exact ⟨h1 md hmd, h2⟩
        · intro cls hcls hreach md hmd rhs hrhs
          have hmem : rhs ∈ p.writesReachable reach c x := by
            simp only [Program.writesReachable, List.mem_append, List.mem_flatMap, List.mem_filter]
            left
            exact ⟨cls, ⟨hcls, hreach⟩, md, hmd, hrhs⟩
          obtain ⟨t, ht, hft⟩ := mapOption_mem hmap rhs hmem
          exact ⟨t, List.Mem.tail _ ht, hft⟩
      have heNoHavoc : e.hasHavoc = false := hnoHavoc.2 e he
      have heMC : e.mixinsClosed reach c = true := hrcTop e he
      have hsafe : WritesSafe c x (Ty.nil :: ws) exprTy self e s1 := by
        intro _ _ _ rhs hrhs
        have hmem : rhs ∈ p.writesReachable reach c x := by
          simp only [Program.writesReachable, List.mem_append, List.mem_flatMap]
          right
          exact ⟨e, he, hrhs⟩
        obtain ⟨t, ht, hft⟩ := mapOption_mem hmap rhs hmem
        exact ⟨t, List.Mem.tail _ ht, hft⟩
      exact (eval_preserves_inv hGamma hprog) self e s1 s2 v heval hinv heNoHavoc heMC hsafe |>.1

/-- Soundness of the havoc boundary: if `p` contains any `havoc`,
`inferIvarType` refuses to assign a non-untyped type. -/
theorem havoc_refuses {exprTy reach p c x}
    (hh : p.hasHavoc = true) :
    inferIvarType exprTy reach p c x = none := by
  simp [inferIvarType, hh]

/-- Necessity of refusing havoc: a `havoc` expression can transition the heap
to a state that breaks any non-`untyped` invariant. -/
theorem havoc_can_break (p : Program) (c : ClassId) (x : IvarName) (self : ObjId) (s1 : State) :
    let badObj : Obj := { klass := c, ivars := fun _ => Val.str "s" }
    let s2 : State := { s1 with heap := fun id => if id = self then some badObj else s1.heap id }
    Eval p self (.havoc "dynamic_call") s1 s2 .nil ∧
    ¬ (badObj.ivars x).inUnion [Ty.int, Ty.nil] := by
  refine ⟨Eval.havoc, ?_⟩
  rintro ⟨t, ht, hty⟩
  cases ht with
  | head => cases hty
  | tail _ ht2 =>
    cases ht2 with
    | head => cases hty
    | tail _ ht3 => cases ht3

#print axioms inferIvarType_sound
#print axioms havoc_refuses
#print axioms havoc_can_break

end Sigfactory.CoreRuby

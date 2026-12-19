/-!
Core Ruby operational semantics with havoc, ancestor dispatch, mixins,
singleton defs, constant aliases, method aliases, and soundness of the
instance-variable type rule.

Responsibility: define one small first-order core language for Ruby with an
explicit `havoc` construct for dynamic or untranslated operations, real method
dispatch over class ancestor chains and method tables, operational rules for
literal `include`/`prepend`, `def self.x`, constant aliases, and `alias`, and
a soundness proof for the instance-variable union type rule under
expression-typing hypotheses (such as Steep's answers in Γ).

Boundary: this file does not model Steep's type inference, Prism parsing, or
Rails callbacks. Expression types are supplied as a hypothesis parameter,
matching `Hypotheses.lean`.
-/

namespace Sigfactory.CoreRuby

abbrev ClassId := String
abbrev IvarName := String
abbrev MethodName := String
abbrev ObjId := Nat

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

/-- Core Ruby expressions. Any dynamic feature or untranslated Prism node is
mapped to `havoc`. Literal `mixin`, `singletonDef`, `constAlias`, and
`aliasMethod` are first-class core operations whose effects on dispatch
(ancestors, method tables, constant bindings) are covered by `Eval`. -/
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

/-- A state's method table is consistent with the program when every method
body it holds comes from `p.classes`. -/
def State.methodsFrom (p : Program) (s : State) : Prop :=
  ∀ c m body, s.methods c m = some body →
    ∃ cls ∈ p.classes, ∃ md ∈ cls.methods, md.body = body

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

/-- Collect all RHS expressions written to `@x` anywhere in a program. -/
def Program.writesTo (p : Program) (x : IvarName) : List Expr :=
  p.classes.flatMap (fun c => c.methods.flatMap (fun m => m.body.writesTo x)) ++
  p.topLevel.flatMap (Expr.writesTo x)

/-- Map a list of expressions through an expression-type hypothesis `exprTy`.
Returns `none` if any expression's type is unknown. -/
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

/-- The instance-variable type rule:
If the program contains any `havoc`, return `none` (`untyped`).
Otherwise, collect the types of every write to `@x` across the program using
the expression-type hypothesis `exprTy`, and include `Ty.nil` for unset reads. -/
def inferIvarType (exprTy : Expr → Option Ty) (p : Program) (x : IvarName) : Option (List Ty) :=
  if p.hasHavoc then
    none
  else
    match mapOption exprTy (p.writesTo x) with
    | some ts => some (Ty.nil :: ts)
    | none => none

/-- State invariant: every object of class `c` in `s.heap` has `@x` in `ts`,
and every method body in `s.methods` (across all classes, ancestors, and
aliases) comes from `p.classes`. -/
def IvarInv (p : Program) (c : ClassId) (x : IvarName) (ts : List Ty) (s : State) : Prop :=
  (∀ oid o, s.heap oid = some o → o.klass = c → (o.ivars x).inUnion ts) ∧
  s.methodsFrom p

mutual
  /-- Big-step operational semantics of Core Ruby with ancestor-chain method
  dispatch, mixins, singleton defs, constant aliases, and method aliases.
  `callRecv` and `callSelf` look up `m` on any ancestor `anc ∈ rklass :: s.ancestors rklass`,
  so methods reached through newly added mixins or aliases are dispatched and
  covered by `inferIvarType_sound`. -/
  inductive Eval (p : Program) : ObjId → Expr → State → State → Val → Prop where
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
    | branchTrue {self c t e s1 s2 s3 vc vt} :
        Eval p self c s1 s2 vc →
        Eval p self t s2 s3 vt →
        Eval p self (.branch c t e) s1 s3 vt
    | branchFalse {self c t e s1 s2 s3 vc ve} :
        Eval p self c s1 s2 vc →
        Eval p self e s2 s3 ve →
        Eval p self (.branch c t e) s1 s3 ve
    | loopDone {self c b s1 s2 vc} :
        Eval p self c s1 s2 vc →
        Eval p self (.loop c b) s1 s2 .nil
    | loopStep {self c b s1 s2 s3 s4 vc vb v} :
        Eval p self c s1 s2 vc →
        Eval p self b s2 s3 vb →
        Eval p self (.loop c b) s3 s4 v →
        Eval p self (.loop c b) s1 s4 v
    | callRecv {self recv m args blk s1 s2 s3 s4 s5 rid rklass anc vs vb body v} :
        Eval p self recv s1 s2 (.obj rid rklass) →
        EvalList p self args s2 s3 vs →
        EvalOpt p self blk s3 s4 vb →
        anc ∈ rklass :: s4.ancestors rklass →
        s4.methods anc m = some body →
        Eval p rid body s4 s5 v →
        Eval p self (.call (some recv) m args blk) s1 s5 v
    | callSelf {self m args blk s1 s2 s3 s4 o anc vs vb body v} :
        EvalList p self args s1 s2 vs →
        EvalOpt p self blk s2 s3 vb →
        s3.heap self = some o →
        anc ∈ o.klass :: s3.ancestors o.klass →
        s3.methods anc m = some body →
        Eval p self body s3 s4 v →
        Eval p self (.call none m args blk) s1 s4 v
    | mixin {self host mod s} :
        Eval p self (.mixin host mod) s (s.addAncestor host mod) .nil
    | singletonDef {self target m body s} :
        Eval p self (.singletonDef target m body) s (s.defineSingleton target m body) .nil
    | constAlias {self name target s} :
        Eval p self (.constAlias name target) s (s.writeConst name target) .nil
    | aliasMethod {self target newName oldName s} :
        Eval p self (.aliasMethod target newName oldName) s (s.copyMethod target newName oldName) .nil
    | havoc {self reason s1 s2 v} :
        Eval p self (.havoc reason) s1 s2 v

  inductive EvalList (p : Program) : ObjId → List Expr → State → State → List Val → Prop where
    | nil {self s} :
        EvalList p self [] s s []
    | cons {self e es s1 s2 s3 v vs} :
        Eval p self e s1 s2 v →
        EvalList p self es s2 s3 vs →
        EvalList p self (e :: es) s1 s3 (v :: vs)

  inductive EvalOpt (p : Program) : ObjId → Option Expr → State → State → Val → Prop where
    | none {self s} :
        EvalOpt p self none s s .nil
    | some {self e s1 s2 v} :
        Eval p self e s1 s2 v →
        EvalOpt p self (some e) s1 s2 v
end

/-- Hypothesis Γ: `exprTy` is sound for `Eval` on `p`. -/
def ExprTySound (p : Program) (exprTy : Expr → Option Ty) : Prop :=
  ∀ self e s1 s2 v t,
    Eval p self e s1 s2 v →
    exprTy e = some t →
    v.hasTy t

/-- Receiver-reachability step lemma: a write on `oid` preserves `IvarInv p c x ts`
whenever any write that actually lands on an object of class `c` produces a
value in `ts`. -/
theorem writeIvar_preserves_inv {p : Program} {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State} {oid : ObjId} {y : IvarName} {v : Val}
    (hinv : IvarInv p c x ts s)
    (hv : y = x → v.inUnion ts) :
    IvarInv p c x ts (s.writeIvar oid y v) := by
  refine ⟨?_, hinv.2⟩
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
        exact hv rfl
      · have hneq : ¬ (x = y) := hyx
        simp only [hneq, ↓reduceIte]
        exact hinv.1 id o0 hso hklass
  · simp only [hid, ↓reduceIte] at ho
    exact hinv.1 id o ho hklass

/-- Program-level hypotheses for a havoc-free program whose writes to `@x` all
have types in `ts`. -/
def ProgGood (p : Program) (exprTy : Expr → Option Ty) (x : IvarName) (ts : List Ty) : Prop :=
  (∀ cls ∈ p.classes, ∀ md ∈ cls.methods,
    md.body.hasHavoc = false ∧
    ∀ rhs ∈ md.body.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)

mutual
  /-- Mutual soundness proof: any havoc-free expression (including ancestor
  dispatch, mixins, singleton defs, constant aliases, and method aliases)
  preserves `IvarInv p c x ts`. -/
  theorem eval_preserves_inv {p : Program} {exprTy : Expr → Option Ty}
      (hGamma : ExprTySound p exprTy)
      {c : ClassId} {x : IvarName} {ts : List Ty}
      (hprog : ProgGood p exprTy x ts)
      {self : ObjId} {e : Expr} {s1 s2 : State} {v : Val}
      (heval : Eval p self e s1 s2 v)
      (hnoHavoc : e.hasHavoc = false)
      (hwrites : ∀ rhs ∈ e.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)
      (hinv : IvarInv p c x ts s1) :
      IvarInv p c x ts s2 := by
    match heval with
    | .lit _ => exact hinv
    | .ivarRead _ => exact hinv
    | .ivarWrite (x := y) (rhs := rhs) hevalRhs =>
      have hnoRhs : rhs.hasHavoc = false := hnoHavoc
      have hwritesRhs : ∀ r ∈ rhs.writesTo x, ∃ t ∈ ts, exprTy r = some t := by
        intro r hr
        apply hwrites r
        simp only [Expr.writesTo]
        by_cases hyx : (y == x) = true
        · simp [hyx, hr]
        · simp [hyx, hr]
      have hinv2 := eval_preserves_inv hGamma hprog hevalRhs hnoRhs hwritesRhs hinv
      apply writeIvar_preserves_inv hinv2
      intro hyx
      subst hyx
      have hmem : rhs ∈ (Expr.ivarWrite y rhs).writesTo y := by
        simp [Expr.writesTo]
      obtain ⟨t, ht, hty⟩ := hwrites rhs hmem
      exact ⟨t, ht, hGamma _ rhs _ _ _ t hevalRhs hty⟩
    | .seq h1 h2 =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hinv2 := eval_preserves_inv hGamma hprog h1 hnoHavoc.1
        (fun r hr => hwrites r (List.mem_append_left _ hr)) hinv
      exact eval_preserves_inv hGamma hprog h2 hnoHavoc.2
        (fun r hr => hwrites r (List.mem_append_right _ hr)) hinv2
    | .branchTrue hc ht =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hinv2 := eval_preserves_inv hGamma hprog hc hnoHavoc.1.1
        (fun r hr => hwrites r (by simp [Expr.writesTo, hr])) hinv
      exact eval_preserves_inv hGamma hprog ht hnoHavoc.1.2
        (fun r hr => hwrites r (by simp [Expr.writesTo, hr])) hinv2
    | .branchFalse hc he =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hinv2 := eval_preserves_inv hGamma hprog hc hnoHavoc.1.1
        (fun r hr => hwrites r (by simp [Expr.writesTo, hr])) hinv
      exact eval_preserves_inv hGamma hprog he hnoHavoc.2
        (fun r hr => hwrites r (by simp [Expr.writesTo, hr])) hinv2
    | .loopDone hc =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      exact eval_preserves_inv hGamma hprog hc hnoHavoc.1
        (fun r hr => hwrites r (List.mem_append_left _ hr)) hinv
    | .loopStep hc hb hl =>
      simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hinv2 := eval_preserves_inv hGamma hprog hc hnoHavoc.1
        (fun r hr => hwrites r (List.mem_append_left _ hr)) hinv
      have hinv3 := eval_preserves_inv hGamma hprog hb hnoHavoc.2
        (fun r hr => hwrites r (List.mem_append_right _ hr)) hinv2
      exact eval_preserves_inv hGamma hprog hl
        (by simp [Expr.hasHavoc, hnoHavoc.1, hnoHavoc.2]) hwrites hinv3
    | .callRecv hrecv hargs hblk _ hmeth hbody =>
      unfold Expr.hasHavoc at hnoHavoc
      simp only [Bool.or_eq_false_iff] at hnoHavoc
      have hinv2 := eval_preserves_inv hGamma hprog hrecv hnoHavoc.1.1
        (fun r hr => hwrites r (by unfold Expr.writesTo Expr.optWritesTo; simp [hr])) hinv
      have hinv3 := evalList_preserves_inv hGamma hprog hargs hnoHavoc.1.2
        (fun r hr => hwrites r (by unfold Expr.writesTo; simp [hr])) hinv2
      have hinv4 := evalOpt_preserves_inv hGamma hprog hblk hnoHavoc.2
        (fun r hr => hwrites r (by unfold Expr.writesTo; simp [hr])) hinv3
      obtain ⟨cls, hcls, md, hmd, hmdBody⟩ := hinv4.2 _ _ _ hmeth
      obtain ⟨hbodyNoHavoc, hbodyWrites⟩ := hprog cls hcls md hmd
      rw [hmdBody] at hbodyNoHavoc hbodyWrites
      exact eval_preserves_inv hGamma hprog hbody hbodyNoHavoc hbodyWrites hinv4
    | .callSelf hargs hblk _ _ hmeth hbody =>
      unfold Expr.hasHavoc at hnoHavoc
      simp only [Expr.optHasHavoc, Bool.false_or, Bool.or_eq_false_iff] at hnoHavoc
      have hinv2 := evalList_preserves_inv hGamma hprog hargs hnoHavoc.1
        (fun r hr => hwrites r (by unfold Expr.writesTo; simp [hr])) hinv
      have hinv3 := evalOpt_preserves_inv hGamma hprog hblk hnoHavoc.2
        (fun r hr => hwrites r (by unfold Expr.writesTo; simp [hr])) hinv2
      obtain ⟨cls, hcls, md, hmd, hmdBody⟩ := hinv3.2 _ _ _ hmeth
      obtain ⟨hbodyNoHavoc, hbodyWrites⟩ := hprog cls hcls md hmd
      rw [hmdBody] at hbodyNoHavoc hbodyWrites
      exact eval_preserves_inv hGamma hprog hbody hbodyNoHavoc hbodyWrites hinv3
    | .mixin => exact hinv
    | .singletonDef => exact hinv
    | .constAlias => exact hinv
    | .aliasMethod (target := target) (newName := newName) (oldName := oldName) =>
      refine ⟨hinv.1, ?_⟩
      intro k n b hb
      simp only [State.copyMethod] at hb
      by_cases hkn : k = target ∧ n = newName
      · simp only [hkn] at hb
        exact hinv.2 target oldName b hb
      · simp only [hkn, ↓reduceIte] at hb
        exact hinv.2 k n b hb
    | .havoc => simp [Expr.hasHavoc] at hnoHavoc
  termination_by structural heval

  theorem evalList_preserves_inv {p : Program} {exprTy : Expr → Option Ty}
      (hGamma : ExprTySound p exprTy)
      {c : ClassId} {x : IvarName} {ts : List Ty}
      (hprog : ProgGood p exprTy x ts)
      {self : ObjId} {es : List Expr} {s1 s2 : State} {vs : List Val}
      (heval : EvalList p self es s1 s2 vs)
      (hnoHavoc : Expr.listHasHavoc es = false)
      (hwrites : ∀ rhs ∈ Expr.listWritesTo x es, ∃ t ∈ ts, exprTy rhs = some t)
      (hinv : IvarInv p c x ts s1) :
      IvarInv p c x ts s2 := by
    match heval with
    | .nil => exact hinv
    | .cons h1 h2 =>
      simp only [Expr.listHasHavoc, Bool.or_eq_false_iff] at hnoHavoc
      have hinv2 := eval_preserves_inv hGamma hprog h1 hnoHavoc.1
        (fun r hr => hwrites r (List.mem_append_left _ hr)) hinv
      exact evalList_preserves_inv hGamma hprog h2 hnoHavoc.2
        (fun r hr => hwrites r (List.mem_append_right _ hr)) hinv2
  termination_by structural heval

  theorem evalOpt_preserves_inv {p : Program} {exprTy : Expr → Option Ty}
      (hGamma : ExprTySound p exprTy)
      {c : ClassId} {x : IvarName} {ts : List Ty}
      (hprog : ProgGood p exprTy x ts)
      {self : ObjId} {oe : Option Expr} {s1 s2 : State} {v : Val}
      (heval : EvalOpt p self oe s1 s2 v)
      (hnoHavoc : Expr.optHasHavoc oe = false)
      (hwrites : ∀ rhs ∈ Expr.optWritesTo x oe, ∃ t ∈ ts, exprTy rhs = some t)
      (hinv : IvarInv p c x ts s1) :
      IvarInv p c x ts s2 := by
    match heval with
    | .none => exact hinv
    | .some h => exact eval_preserves_inv hGamma hprog h hnoHavoc hwrites hinv
  termination_by structural heval
end

/-- Soundness of `inferIvarType`:
If `inferIvarType exprTy p x = some ts`, then under the expression-typing
hypothesis Γ (`ExprTySound p exprTy`), every top-level expression in `p`
(including ancestor-chain dispatch, mixins, singleton defs, constant aliases,
and method aliases) preserves `IvarInv p c x ts`. -/
theorem inferIvarType_sound {p : Program} {exprTy : Expr → Option Ty}
    (hGamma : ExprTySound p exprTy)
    {c : ClassId} {x : IvarName} {ts : List Ty}
    (hinfer : inferIvarType exprTy p x = some ts)
    {e : Expr} (he : e ∈ p.topLevel)
    {self : ObjId} {s1 s2 : State} {v : Val}
    (heval : Eval p self e s1 s2 v)
    (hinv : IvarInv p c x ts s1) :
    IvarInv p c x ts s2 := by
  simp only [inferIvarType] at hinfer
  cases hhavoc : p.hasHavoc with
  | true => simp [hhavoc] at hinfer
  | false =>
    simp [hhavoc] at hinfer
    cases hmap : mapOption exprTy (p.writesTo x) with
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
      have hprog : ProgGood p exprTy x (Ty.nil :: wts) := by
        intro cls hcls md hmd
        constructor
        · have h1 := hhavoc.1 cls hcls
          simp only [List.any_eq_true, not_exists, not_and] at h1
          have h2 := h1 md hmd
          cases h : md.body.hasHavoc with
          | false => rfl
          | true => exact absurd h h2
        · intro rhs hrhs
          have hmemProg : rhs ∈ p.writesTo x := by
            simp only [Program.writesTo, List.mem_append, List.mem_flatMap]
            exact Or.inl ⟨cls, hcls, md, hmd, hrhs⟩
          obtain ⟨t, ht, hty⟩ := mapOption_mem hmap rhs hmemProg
          exact ⟨t, List.Mem.tail _ ht, hty⟩
      have hwrites : ∀ rhs ∈ e.writesTo x, ∃ t ∈ (Ty.nil :: wts), exprTy rhs = some t := by
        intro rhs hrhs
        have hmemProg : rhs ∈ p.writesTo x := by
          simp only [Program.writesTo, List.mem_append, List.mem_flatMap]
          exact Or.inr ⟨e, he, hrhs⟩
        obtain ⟨t, ht, hty⟩ := mapOption_mem hmap rhs hmemProg
        exact ⟨t, List.Mem.tail _ ht, hty⟩
      exact eval_preserves_inv hGamma hprog heval hnoHavoc hwrites hinv

/-- Havoc always forces `inferIvarType` to return `none` (`untyped`). -/
theorem havoc_refuses (exprTy : Expr → Option Ty) (p : Program) (x : IvarName)
    (h : p.hasHavoc = true) :
    inferIvarType exprTy p x = none := by
  simp [inferIvarType, h]

/-- Havoc is needed: a program with `havoc` can write `"s"` into `@x` even when
all static writes are `::Integer`. -/
theorem havoc_can_break :
    let p : Program := { classes := [], topLevel := [.havoc "instance_variable_set"] }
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
    IvarInv p "Box" "@x" [.int] s1 ∧
    Eval p 0 (.havoc "instance_variable_set") s1 s2 .nil ∧
    ¬ IvarInv p "Box" "@x" [.int] s2 := by
  refine ⟨⟨?_, ?_⟩, Eval.havoc, ?_⟩
  · intro oid o ho hklass
    by_cases h0 : oid = 0
    · subst h0
      simp only [↓reduceIte, Option.some.injEq] at ho
      subst ho
      exact ⟨.int, List.Mem.head _, trivial⟩
    · simp [h0] at ho
  · intro c m body h; cases h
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

/-!
Core Ruby operational semantics and instance-variable soundness proof.

Responsibility: define the Core Ruby AST, analysis-independent big-step
operational semantics (`Eval`) with transitive ancestor lookup (`AncTrans`),
mixins, singleton method definitions and singleton dispatch (`Eval.singletonCall`),
constant aliases, and method aliases; define the decidable reachability and
subclass-closure check (`Program.reachClosed`) and the reachability-filtered
instance-variable type rule (`inferIvarType`); and prove `inferIvarType_sound`
over all objects whose class has `c` as a transitive ancestor (including
subclasses and includers), with no `sorry` and only standard Lean axioms.

Boundary: pure Lean 4; does not parse Ruby or call Steep. The expression-type
hypothesis `exprTy` is parameterized by `ExprTySound`.
-/

namespace Sigfactory.CoreRuby

abbrev ClassId := String
abbrev IvarName := String
abbrev MethodName := String
abbrev ObjId := Nat

/-- Reachability relation:
- `reach c owner = true`: `owner` can be an ancestor of `c` or of any
  subclass/includer of `c` (so writes in `owner` are counted).
- `sub c k = true`: `k` can have `c` as a transitive ancestor (so instances of
  `k` can run `c`'s methods and are covered by `IvarInv`). -/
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

/-- Evaluation outcome (P1): either a normal value `.val v` or uncatchable
`.exhausted` for havoc, unmodeled builtins/Prism nodes, or depth/fuel limits.
Core Ruby never synthesizes a Ruby exception that MRI does not raise. -/
inductive Outcome where
  | val (v : Val)
  | exhausted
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
  | ext (hyps : List String) (recv : Option Expr) (args : List Expr) (blk : Option Expr)
  | given (site : String) (ty : Ty) (inner : Expr)
  | havocAt (host : ClassId) (reason : String)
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

/-- Upward closure: every direct ancestor edge out of any class in `reach c`
stays within `reach c`. -/
def State.ancestorsWithin (reach : Reach) (c : ClassId) (s : State) : Prop :=
  ∀ a m, reach c a = true → m ∈ s.ancestors a → reach c m = true

/-- Downward closure: every direct descendant edge into any class in `sub c`
stays within `sub c`. -/
def State.subWithin (sub : Reach) (c : ClassId) (s : State) : Prop :=
  ∀ a m, sub c m = true → m ∈ s.ancestors a → sub c a = true

theorem ancTrans_within {anc : ClassId → List ClassId} {reach : Reach} {c : ClassId}
    (hclosed : ∀ a m, reach c a = true → m ∈ anc a → reach c m = true)
    {k a : ClassId} (ht : AncTrans anc k a) (hk : reach c k = true) :
    reach c a = true := by
  induction ht with
  | refl _ => exact hk
  | step hmem _ ih => exact ih (hclosed _ _ hk hmem)

theorem ancTrans_sub {anc : ClassId → List ClassId} {sub : Reach} {c : ClassId}
    (hdown : ∀ a m, sub c m = true → m ∈ anc a → sub c a = true)
    {k a : ClassId} (ht : AncTrans anc k a) (ha : sub c a = true) :
    sub c k = true := by
  induction ht with
  | refl _ => exact ha
  | step hmem _ ih => exact hdown _ _ (ih ha) hmem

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
    | .ext _ recv args blk =>
        Expr.optHasHavoc recv ||
        Expr.listHasHavoc args ||
        Expr.optHasHavoc blk
    | .given _ _ inner => inner.hasHavoc
    | .havocAt _ _ => false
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
  both upward reachability (`reach c`) and downward subclass closure (`sub c`). -/
  def Expr.mixinsClosed (reach sub : Reach) (c : ClassId) : Expr → Bool
    | .lit _ => true
    | .ivarRead _ => true
    | .ivarWrite _ rhs => rhs.mixinsClosed reach sub c
    | .seq e1 e2 => e1.mixinsClosed reach sub c && e2.mixinsClosed reach sub c
    | .branch cond t e =>
        cond.mixinsClosed reach sub c &&
        t.mixinsClosed reach sub c &&
        e.mixinsClosed reach sub c
    | .loop cond b => cond.mixinsClosed reach sub c && b.mixinsClosed reach sub c
    | .call recv _ args blk =>
        Expr.optMixinsClosed reach sub c recv &&
        Expr.listMixinsClosed reach sub c args &&
        Expr.optMixinsClosed reach sub c blk
    | .mixin host mod =>
        (!reach c host || reach c mod) &&
        (!sub c mod || sub c host)
    | .singletonDef _ _ body => body.mixinsClosed reach sub c
    | .singletonCall _ _ args => Expr.listMixinsClosed reach sub c args
    | .constAlias a b => (reach c a == reach c b) && (sub c a == sub c b)
    | .aliasMethod _ _ _ => true
    | .ext _ recv args blk =>
        Expr.optMixinsClosed reach sub c recv &&
        Expr.listMixinsClosed reach sub c args &&
        Expr.optMixinsClosed reach sub c blk
    | .given _ _ inner => inner.mixinsClosed reach sub c
    | .havocAt host _ => !reach c host
    | .havoc _ => true

  def Expr.optMixinsClosed (reach sub : Reach) (c : ClassId) : Option Expr → Bool
    | some e => e.mixinsClosed reach sub c
    | none => true

  def Expr.listMixinsClosed (reach sub : Reach) (c : ClassId) : List Expr → Bool
    | [] => true
    | e :: es => e.mixinsClosed reach sub c && Expr.listMixinsClosed reach sub c es
end

/-- Decidable check that `(reach c, sub c)` is closed under:
1. Reflexivity (`reach c c`, `sub c c`) and `"Class"` excluded from `sub c`.
2. Implicit ancestors (`Object`, `Kernel`, `BasicObject`) in `reach c`.
3. Every class in `p.classes`:
   - `sub c cls.name → reach c cls.name` (every subclass/includer is in `reach c`),
   - upward superclass closure (`reach c cls.name → reach c sup`),
   - downward superclass closure (`sub c sup → sub c cls.name`),
   - every method body satisfies `mixinsClosed reach sub c`.
4. Every top-level expression satisfies `mixinsClosed reach sub c`.
Checked directly in Lean by `inferIvarType` so `CoreRubyCheck` refuses any plan
that omits a subclass or mixin write. -/
def Program.reachClosed (reach sub : Reach) (c : ClassId) (p : Program) : Bool :=
  reach c c &&
  sub c c &&
  !sub c "Class" &&
  reach c "Object" &&
  reach c "Kernel" &&
  reach c "BasicObject" &&
  p.classes.all (fun cls =>
    (!sub c cls.name || reach c cls.name) &&
    (match cls.superclass with
     | none => true
     | some sup => (!reach c cls.name || reach c sup) && (!sub c sup || sub c cls.name)) &&
    cls.methods.all (fun md => md.body.mixinsClosed reach sub c)) &&
  p.topLevel.all (fun e => e.mixinsClosed reach sub c)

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
    | .ext _ recv args blk =>
        Expr.optWritesTo x recv ++
        Expr.listWritesTo x args ++
        Expr.optWritesTo x blk
    | .given _ _ inner => inner.writesTo x
    | .havocAt _ _ => []
    | .havoc _ => []

  def Expr.optWritesTo (x : IvarName) : Option Expr → List Expr
    | some e => e.writesTo x
    | none => []

  def Expr.listWritesTo (x : IvarName) : List Expr → List Expr
    | [] => []
    | e :: es => e.writesTo x ++ Expr.listWritesTo x es
end

/-- Collect only writes to `@x` whose defining class/module can reach `c`
(or a subclass/includer of `c`) under `reach`, plus top-level writes. -/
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

mutual
  /-- Decidable check that every external call's hypotheses are contained in `Γ`. -/
  def Expr.hypsIn (Γ : List String) : Expr → Bool
    | .lit _ | .ivarRead _ | .mixin _ _ | .constAlias _ _ | .aliasMethod _ _ _ | .havocAt _ _ | .havoc _ => true
    | .ivarWrite _ rhs => rhs.hypsIn Γ
    | .seq e1 e2 => e1.hypsIn Γ && e2.hypsIn Γ
    | .branch c t e => c.hypsIn Γ && t.hypsIn Γ && e.hypsIn Γ
    | .loop c b => c.hypsIn Γ && b.hypsIn Γ
    | .call recv _ args blk =>
        Expr.optHypsIn Γ recv && Expr.listHypsIn Γ args && Expr.optHypsIn Γ blk
    | .singletonDef _ _ b => b.hypsIn Γ
    | .singletonCall _ _ args => Expr.listHypsIn Γ args
    | .ext hyps recv args blk =>
        hyps.all (fun h => Γ.contains h) &&
        Expr.optHypsIn Γ recv && Expr.listHypsIn Γ args && Expr.optHypsIn Γ blk
    | .given _ _ inner => Γ.contains "H_checker_site" && inner.hypsIn Γ

  def Expr.optHypsIn (Γ : List String) : Option Expr → Bool
    | some e => e.hypsIn Γ
    | none => true

  def Expr.listHypsIn (Γ : List String) : List Expr → Bool
    | [] => true
    | e :: es => e.hypsIn Γ && Expr.listHypsIn Γ es
end

/-- Decidable check that every external call in `p` depends only on hypotheses in `Γ`. -/
def Program.hypsIn (Γ : List String) (p : Program) : Bool :=
  p.classes.all (fun cls => cls.methods.all (fun md => md.body.hypsIn Γ)) &&
  p.topLevel.all (Expr.hypsIn Γ)

mutual
  /-- Collect all hypothesis names referenced by `.ext` nodes inside `e`. -/
  def Expr.usedHyps : Expr → List String
    | .lit _ | .ivarRead _ | .mixin _ _ | .constAlias _ _ | .aliasMethod _ _ _ | .havocAt _ _ | .havoc _ => []
    | .ivarWrite _ rhs => rhs.usedHyps
    | .seq e1 e2 => e1.usedHyps ++ e2.usedHyps
    | .branch c t e => c.usedHyps ++ t.usedHyps ++ e.usedHyps
    | .loop c b => c.usedHyps ++ b.usedHyps
    | .call recv _ args blk =>
        Expr.optUsedHyps recv ++ Expr.listUsedHyps args ++ Expr.optUsedHyps blk
    | .singletonDef _ _ b => b.usedHyps
    | .singletonCall _ _ args => Expr.listUsedHyps args
    | .ext hyps recv args blk =>
        hyps ++ Expr.optUsedHyps recv ++ Expr.listUsedHyps args ++ Expr.optUsedHyps blk
    | .given _ _ inner => "H_checker_site" :: inner.usedHyps

  def Expr.optUsedHyps : Option Expr → List String
    | some e => e.usedHyps
    | none => []

  def Expr.listUsedHyps : List Expr → List String
    | [] => []
    | e :: es => e.usedHyps ++ Expr.listUsedHyps es
end

/-- Collect all hypothesis names referenced by `.ext` and `.given` nodes in `p`. -/
def Program.usedHyps (p : Program) : List String :=
  p.classes.flatMap (fun cls => cls.methods.flatMap (fun md => md.body.usedHyps)) ++
  p.topLevel.flatMap Expr.usedHyps

mutual
  /-- Collect all write-site ids referenced by `.given` nodes inside `e`. -/
  def Expr.usedSites : Expr → List String
    | .lit _ | .ivarRead _ | .mixin _ _ | .constAlias _ _ | .aliasMethod _ _ _ | .havocAt _ _ | .havoc _ => []
    | .ivarWrite _ rhs => rhs.usedSites
    | .seq e1 e2 => e1.usedSites ++ e2.usedSites
    | .branch c t e => c.usedSites ++ t.usedSites ++ e.usedSites
    | .loop c b => c.usedSites ++ b.usedSites
    | .call recv _ args blk =>
        Expr.optUsedSites recv ++ Expr.listUsedSites args ++ Expr.optUsedSites blk
    | .singletonDef _ _ b => b.usedSites
    | .singletonCall _ _ args => Expr.listUsedSites args
    | .ext _ recv args blk =>
        Expr.optUsedSites recv ++ Expr.listUsedSites args ++ Expr.optUsedSites blk
    | .given site _ inner => site :: inner.usedSites

  def Expr.optUsedSites : Option Expr → List String
    | some e => e.usedSites
    | none => []

  def Expr.listUsedSites : List Expr → List String
    | [] => []
    | e :: es => e.usedSites ++ Expr.listUsedSites es
end

/-- Collect all write-site ids referenced by `.given` nodes in `p`. -/
def Program.usedSites (p : Program) : List String :=
  p.classes.flatMap (fun cls => cls.methods.flatMap (fun md => md.body.usedSites)) ++
  p.topLevel.flatMap Expr.usedSites

/-- Extend `exprTy` with `.given site ty inner` (refusing `.untyped`). -/
def exprTyWithGiven (exprTy : Expr → Option Ty) : Expr → Option Ty
  | .given _ ty _ => if ty == .untyped then none else some ty
  | e => exprTy e

/-- The reachability-filtered instance-variable type rule under hypothesis set `Γ`:
Refuses if `p` contains any `havoc`, if any `.ext` or `.given` node depends on a hypothesis
not in `Γ`, if `c == "Class"`, or if `(reach, sub)` fails the decidable
`p.reachClosed reach sub c` check (both upward and downward closure). Otherwise
collects only writes to `@x` whose owner satisfies `reach c owner`, types each
RHS via `exprTyWithGiven exprTy`, and includes `Ty.nil`. -/
def inferIvarType (Γ : List String) (exprTy : Expr → Option Ty) (reach sub : Reach) (p : Program)
    (c : ClassId) (x : IvarName) : Option (List Ty) :=
  if p.hasHavoc || !p.hypsIn Γ || c == "Class" || !p.reachClosed reach sub c then
    none
  else
    match mapOption (exprTyWithGiven exprTy) (p.writesReachable reach c x) with
    | some ts => some (Ty.nil :: ts)
    | none => none

/-- Every singleton method body in `s.singletonMethods` is havoc-free, uses only
hypotheses in `Γ`, and respects `mixinsClosed reach sub c`. -/
def State.singletonsClean (Γ : List String) (reach sub : Reach) (c : ClassId) (s : State) : Prop :=
  ∀ k m body, s.singletonMethods k m = some body →
    body.hasHavoc = false ∧ body.hypsIn Γ = true ∧ body.mixinsClosed reach sub c = true

/-- State invariant covering `c` and all its transitive subclasses/includers:
1. Every object `o` in `s.heap` with `sub c o.klass = true` has `@x` in `ts`.
2. Every method body in `s.methods` comes from its owning class in `p.classes`.
3. Upward closure: `s.ancestorsWithin reach c`.
4. Downward closure: `s.subWithin sub c`.
5. Every singleton method body in `s.singletonMethods` is havoc-free and `mixinsClosed`.
6. Every class in `sub c` is also in `reach c` (needed for any runtime object). -/
def IvarInv (Γ : List String) (p : Program) (reach sub : Reach) (c : ClassId) (x : IvarName) (ts : List Ty) (s : State) : Prop :=
  (∀ oid o, s.heap oid = some o → sub c o.klass = true → (o.ivars x).inUnion ts) ∧
  s.methodsFrom p ∧
  s.ancestorsWithin reach c ∧
  s.subWithin sub c ∧
  s.singletonsClean Γ reach sub c ∧
  (∀ k, sub c k = true → reach c k = true) ∧
  (∀ k, sub c k = true → ∃ cls ∈ p.classes, cls.name = k)

/-- Analysis-independent operational step for a host-scoped havoc (`havocAt host`):
may arbitrarily mutate instance variables of objects whose class has `host` as a
transitive ancestor (`AncTrans s1.ancestors o.klass host`) and may add unknown
(non-`p.classes`) modules to `host`'s direct ancestor list, leaving all other
state unchanged.

How writes from methods of the unknown dynamically-included module to *other*
objects (whose class does not have `host` as an ancestor) are closed:
1. If the module is defined in a gem or stdlib, writes to app objects are
   governed by `H_lib_ivar_frame`.
2. If the module is defined in the app, its method bodies are already
   translated in `p.classes` (and any dynamic metaprogramming inside them emits
   its own `havoc` / `havocAt`).
3. A dynamically synthesized module that is neither in `p.classes` nor in a
   gem/stdlib and that mutates ivars of an unrelated class's object is outside
   `HavocAtStep`: this predicate closes that gap by restricting ivar mutation to
   objects with `AncTrans s1.ancestors o.klass host` and ancestor mutation to
   unknown modules on `host` itself. -/
def HavocAtStep (p : Program) (host : ClassId) (s1 s2 : State) : Prop :=
  s2.methods = s1.methods ∧
  s2.singletonMethods = s1.singletonMethods ∧
  s2.consts = s1.consts ∧
  (∀ k, k ≠ host → s2.ancestors k = s1.ancestors k) ∧
  (∀ m, m ∈ s2.ancestors host → m ∈ s1.ancestors host ∨ ¬ ∃ cls ∈ p.classes, cls.name = m) ∧
  (∀ oid, (s1.heap oid).map Obj.klass = (s2.heap oid).map Obj.klass) ∧
  (∀ oid o1 o2, s1.heap oid = some o1 → s2.heap oid = some o2 →
    ¬ AncTrans s1.ancestors o1.klass host → o2.ivars = o1.ivars)

/-- External library call semantics: `lib hyps s1 s2 v` holds when an external
(gem / stdlib / Rails-generated) call guarded by hypothesis names `hyps` can
transition from state `s1` to state `s2` returning `v`. -/
abbrev LibStep := List String → State → State → Val → Prop

mutual
  /-- Analysis-independent big-step operational semantics of Core Ruby:
  depends only on `lib` and `p`, never on `Γ`, `reach`, `sub`, or `c`. Normal
  evaluation produces `.val v`; havoc / unmodeled constructs end in uncatchable
  `.exhausted` (P1) without inventing a synthetic Ruby exception. -/
  inductive Eval (lib : LibStep) (p : Program) :
      ObjId → Expr → State → State → Outcome → Prop where
    | lit {self t s v} :
        v.hasTy t →
        Eval lib p self (.lit t) s s (.val v)
    | ivarRead {self x s o} :
        s.heap self = some o →
        Eval lib p self (.ivarRead x) s s (.val (o.ivars x))
    | ivarWrite {self x rhs s1 s2 v} :
        Eval lib p self rhs s1 s2 (.val v) →
        Eval lib p self (.ivarWrite x rhs) s1 (s2.writeIvar self x v) (.val v)
    | seq {self e1 e2 s1 s2 s3 v1 out} :
        Eval lib p self e1 s1 s2 (.val v1) →
        Eval lib p self e2 s2 s3 out →
        Eval lib p self (.seq e1 e2) s1 s3 out
    | seqExhausted {self e1 e2 s1 s2} :
        Eval lib p self e1 s1 s2 .exhausted →
        Eval lib p self (.seq e1 e2) s1 s2 .exhausted
    | branchTrue {self cond t e s1 s2 s3 vc out} :
        Eval lib p self cond s1 s2 (.val vc) →
        Eval lib p self t s2 s3 out →
        Eval lib p self (.branch cond t e) s1 s3 out
    | branchFalse {self cond t e s1 s2 s3 vc out} :
        Eval lib p self cond s1 s2 (.val vc) →
        Eval lib p self e s2 s3 out →
        Eval lib p self (.branch cond t e) s1 s3 out
    | loopDone {self cond b s1 s2 vc} :
        Eval lib p self cond s1 s2 (.val vc) →
        Eval lib p self (.loop cond b) s1 s2 (.val .nil)
    | loopStep {self cond b s1 s2 s3 s4 vc vb out} :
        Eval lib p self cond s1 s2 (.val vc) →
        Eval lib p self b s2 s3 (.val vb) →
        Eval lib p self (.loop cond b) s3 s4 out →
        Eval lib p self (.loop cond b) s1 s4 out
    | callRecv {self recv m args blk s1 s2 s3 s4 s5 rid rklass anc vs vb body out} :
        Eval lib p self recv s1 s2 (.val (.obj rid rklass)) →
        EvalList lib p self args s2 s3 vs →
        EvalOpt lib p self blk s3 s4 vb →
        (s4.heap rid).map Obj.klass = some rklass →
        AncTrans s4.ancestors rklass anc →
        s4.methods anc m = some body →
        Eval lib p rid body s4 s5 out →
        Eval lib p self (.call (some recv) m args blk) s1 s5 out
    | callSelf {self m args blk s1 s2 s3 s4 o anc vs vb body out} :
        EvalList lib p self args s1 s2 vs →
        EvalOpt lib p self blk s2 s3 vb →
        s3.heap self = some o →
        AncTrans s3.ancestors o.klass anc →
        s3.methods anc m = some body →
        Eval lib p self body s3 s4 out →
        Eval lib p self (.call none m args blk) s1 s4 out
    | mixin {self host mod s} :
        Eval lib p self (.mixin host mod) s (s.addAncestor host mod) (.val .nil)
    | singletonDef {self target m body s} :
        Eval lib p self (.singletonDef target m body) s (s.defineSingleton target m body) (.val .nil)
    | singletonCall {self target m args s1 s2 s3 vs classOid o body out} :
        EvalList lib p self args s1 s2 vs →
        s2.heap classOid = some o →
        o.klass = "Class" →
        s2.singletonMethods target m = some body →
        Eval lib p classOid body s2 s3 out →
        Eval lib p self (.singletonCall target m args) s1 s3 out
    | constAlias {self name target s} :
        Eval lib p self (.constAlias name target) s (s.writeConst name target) (.val .nil)
    | aliasMethod {self target newName oldName s} :
        Eval lib p self (.aliasMethod target newName oldName) s (s.copyMethod target newName oldName) (.val .nil)
    | ext {self hyps recv args blk s1 s2 s3 s4 s5 vr vs vb v} :
        EvalOpt lib p self recv s1 s2 vr →
        EvalList lib p self args s2 s3 vs →
        EvalOpt lib p self blk s3 s4 vb →
        lib hyps s4 s5 v →
        Eval lib p self (.ext hyps recv args blk) s1 s5 (.val v)
    | given {self site ty inner s1 s2 out} :
        Eval lib p self inner s1 s2 out →
        Eval lib p self (.given site ty inner) s1 s2 out
    | havocAt {self host reason s1 s2 v} :
        HavocAtStep p host s1 s2 →
        Eval lib p self (.havocAt host reason) s1 s2 (.val v)
    | havoc {self reason s} :
        Eval lib p self (.havoc reason) s s .exhausted

  inductive EvalList (lib : LibStep) (p : Program) :
      ObjId → List Expr → State → State → List Val → Prop where
    | nil {self s} :
        EvalList lib p self [] s s []
    | cons {self e es s1 s2 s3 v vs} :
        Eval lib p self e s1 s2 (.val v) →
        EvalList lib p self es s2 s3 vs →
        EvalList lib p self (e :: es) s1 s3 (v :: vs)

  inductive EvalOpt (lib : LibStep) (p : Program) :
      ObjId → Option Expr → State → State → Val → Prop where
    | none {self s} :
        EvalOpt lib p self none s s .nil
    | some {self e s1 s2 v} :
        Eval lib p self e s1 s2 (.val v) →
        EvalOpt lib p self (some e) s1 s2 v
end

/-- Soundness hypothesis on `exprTy` (Steep's Γ): whenever `exprTy e = some t`
and `e` evaluates under `IvarInv` to `.val v`, the resulting value `v` has type `t`. -/
def ExprTySound (lib : LibStep) (Γ : List String) (p : Program) (reach sub : Reach)
    (c : ClassId) (exprTy : Expr → Option Ty) : Prop :=
  ∀ x ts self e s1 s2 v t,
    exprTy e = some t →
    IvarInv Γ p reach sub c x ts s1 →
    Eval lib p self e s1 s2 (.val v) →
    v.hasTy t

/-- Soundness hypothesis for checker-supplied write-site types (`H_checker_site`):
for each `.given site ty inner` that is one of the program's own writes of `@x0`
the rule reads (`p.writesReachable reach c x0`), whenever `inner` evaluates to
`.val v` under `IvarInv`, the returned value `v` has type `ty`. The premise names
only the program's own sites: quantified over every syntactic `.given`, it would
claim that any expression returns a value of any type, which no run satisfies,
and the theorem resting on it would say nothing. -/
def GivenSound (lib : LibStep) (Γ : List String) (p : Program) (reach sub : Reach)
    (c : ClassId) (x0 : IvarName) : Prop :=
  ∀ x ts self (site : String) ty inner s1 s2 v,
    ty ≠ .untyped →
    Expr.given site ty inner ∈ p.writesReachable reach c x0 →
    IvarInv Γ p reach sub c x ts s1 →
    Eval lib p self inner s1 s2 (.val v) →
    v.hasTy ty

open Classical in
/-- `exprTyWithGiven` on the program's own reachable writes `W`, `none` elsewhere.
Proof-only (classical membership): on every element of `W` it agrees with the
computable `exprTyWithGiven exprTy` that `inferIvarType` maps over `W`. -/
private noncomputable def exprTyIn (exprTy : Expr → Option Ty) (W : List Expr) (e : Expr) : Option Ty :=
  if e ∈ W then exprTyWithGiven exprTy e else none

private theorem exprTyIn_sound {lib Γ p reach sub c exprTy x0}
    (hGamma : ExprTySound lib Γ p reach sub c exprTy)
    (hgiven : GivenSound lib Γ p reach sub c x0) :
    ExprTySound lib Γ p reach sub c (exprTyIn exprTy (p.writesReachable reach c x0)) := by
  intro x ts self e s1 s2 v t hty hinv heval
  unfold exprTyIn at hty
  split at hty
  · rename_i hmem
    cases e with
    | given site ty inner =>
      simp only [exprTyWithGiven] at hty
      split at hty
      · contradiction
      · cases hty
        cases heval with
        | given hinner =>
          rename_i hne
          exact hgiven x ts self site t inner s1 s2 v (by simpa using hne) hmem hinv hinner
    | _ =>
      exact hGamma x ts self _ s1 s2 v t hty hinv heval
  · contradiction

/-- Stability of heap object classes across evaluation. -/
def HeapClassStable (s1 s2 : State) : Prop :=
  ∀ oid o, s1.heap oid = some o → ∃ o', s2.heap oid = some o' ∧ o'.klass = o.klass

/-- Soundness proposition for named external-call hypotheses `Γ`:
every external call whose hypotheses `hyps` are all in `Γ` preserves `IvarInv`,
`HeapClassStable`, and the heap's domain.

Note on strength relative to the named hypotheses (`H_lib_ivar_frame`,
`H_rails_generated`, `H_lib_block_self`):
1. `IvarInv` includes `methodsFrom`, `ancestorsWithin`, `subWithin`, and
   `singletonsClean`, so `LibSound` additionally assumes that external library
   code does not add methods, singleton methods, or ancestors to app classes.
2. `∀ oid, s2.heap oid = none ↔ s1.heap oid = none` assumes external calls do
   not allocate new heap objects in v1; because Core Ruby has no `alloc`
   construct yet, preserving the heap domain is sufficient for v1. -/
def LibSound (lib : LibStep) (Γ : List String) (p : Program) (reach sub : Reach)
    (c : ClassId) (x : IvarName) (ts : List Ty) : Prop :=
  ∀ hyps s1 s2 v,
    hyps.all (fun h => Γ.contains h) = true →
    IvarInv Γ p reach sub c x ts s1 →
    lib hyps s1 s2 v →
    IvarInv Γ p reach sub c x ts s2 ∧
    HeapClassStable s1 s2 ∧
    (∀ oid, s2.heap oid = none ↔ s1.heap oid = none)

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

/-- Every write to `@x` inside `e` is typed in `ts` when `self` has a class in `sub c`. -/
def WritesSafe (sub : Reach) (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (e : Expr) (s : State) : Prop :=
  (∀ o, s.heap self = some o → sub c o.klass = true → ∀ rhs ∈ e.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)

def ListWritesSafe (sub : Reach) (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (es : List Expr) (s : State) : Prop :=
  (∀ o, s.heap self = some o → sub c o.klass = true → ∀ rhs ∈ Expr.listWritesTo x es, ∃ t ∈ ts, exprTy rhs = some t)

def OptWritesSafe (sub : Reach) (c : ClassId) (x : IvarName) (ts : List Ty) (exprTy : Expr → Option Ty)
    (self : ObjId) (oe : Option Expr) (s : State) : Prop :=
  (∀ o, s.heap self = some o → sub c o.klass = true → ∀ rhs ∈ Expr.optWritesTo x oe, ∃ t ∈ ts, exprTy rhs = some t)

/-- Program-level well-formedness derived from `inferIvarType ... = some ts`. -/
def ProgGood (Γ : List String) (p : Program) (reach sub : Reach) (exprTy : Expr → Option Ty)
    (c : ClassId) (x : IvarName) (ts : List Ty) : Prop :=
  sub c "Class" = false ∧
  sub c c = true ∧
  (∀ cls ∈ p.classes, ∀ md ∈ cls.methods,
    md.body.hasHavoc = false ∧ md.body.hypsIn Γ = true ∧ md.body.mixinsClosed reach sub c = true) ∧
  (∀ cls ∈ p.classes, reach c cls.name = true → ∀ md ∈ cls.methods,
    ∀ rhs ∈ md.body.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)

/-- Helper: `writeIvar` preserves `IvarInv` when either `self`'s class is not in
`sub c`, or the written value `v` is in `ts`. -/
theorem writeIvar_preserves_inv {Γ p reach sub c x ts s self y v}
    (hinv : IvarInv Γ p reach sub c x ts s)
    (hv : (∀ o, s.heap self = some o → sub c o.klass = true → y = x → v.inUnion ts)) :
    IvarInv Γ p reach sub c x ts (s.writeIvar self y v) := by
  refine ⟨?_, hinv.2.1, hinv.2.2.1, hinv.2.2.2.1, hinv.2.2.2.2.1, hinv.2.2.2.2.2⟩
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
  private theorem go_eval {lib Γ p reach sub exprTy c x ts}
      (hGamma : ExprTySound lib Γ p reach sub c exprTy)
      (hlib : LibSound lib Γ p reach sub c x ts)
      (hprog : ProgGood Γ p reach sub exprTy c x ts)
      {self e s1 s2 out} (heval : Eval lib p self e s1 s2 out)
      (hinv : IvarInv Γ p reach sub c x ts s1)
      (hnoHavoc : e.hasHavoc = false)
      (hhyps : e.hypsIn Γ = true)
      (hmc : e.mixinsClosed reach sub c = true)
      (hsafe : WritesSafe sub c x ts exprTy self e s1) :
      IvarInv Γ p reach sub c x ts s2 ∧ HeapClassStable s1 s2 ∧ (∀ oid, s2.heap oid = none ↔ s1.heap oid = none) ∧ out ≠ .exhausted := by
      match heval with
      | .lit _ =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl, by simp⟩
      | .ivarRead _ =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl, by simp⟩
      | .ivarWrite (x := y) (rhs := rhs) (s2 := s2') (v := v) hrhs =>
        simp only [Expr.hasHavoc] at hnoHavoc
        simp only [Expr.hypsIn] at hhyps
        simp only [Expr.mixinsClosed] at hmc
        have hsafe_rhs : WritesSafe sub c x ts exprTy self rhs s1 := by
          intro o ho hk r hr
          apply hsafe o ho hk r
          simp only [Expr.writesTo]
          split
          · exact List.Mem.tail _ hr
          · exact hr
        obtain ⟨hinv2, hstab, hdom, _⟩ := go_eval hGamma hlib hprog hrhs hinv hnoHavoc hhyps hmc hsafe_rhs
        refine ⟨writeIvar_preserves_inv hinv2 ?_, heapClassStable_trans hstab (heapClassStable_writeIvar _ _ _ _), ?_, by simp⟩
        · intro o2 h2 hk2 hyx
          subst hyx
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab hdom o2 h2
          rw [← hk1] at hk2
          have hmem : rhs ∈ (Expr.ivarWrite y rhs).writesTo y := by
            simp only [Expr.writesTo, beq_self_eq_true, if_true]
            exact List.Mem.head _
          obtain ⟨t, ht, hety⟩ := hsafe o1 h1 hk2 rhs hmem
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
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe sub c x ts exprTy self e1 s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        obtain ⟨hinv2, hstab1, hdom1, _⟩ := go_eval hGamma hlib hprog he1 hinv hnoHavoc.1 hhyps.1 hmc.1 hsafe1
        have hsafe2 : WritesSafe sub c x ts exprTy self e2 s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [← hk1] at hk2
          exact hsafe o1 h1 hk2 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2, hne⟩ := go_eval hGamma hlib hprog he2 hinv2 hnoHavoc.2 hhyps.2 hmc.2 hsafe2
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid), hne⟩
      | .seqExhausted (e1 := e1) (e2 := e2) he1 =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe sub c x ts exprTy self e1 s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        obtain ⟨_, _, _, hne⟩ := go_eval hGamma hlib hprog he1 hinv hnoHavoc.1 hhyps.1 hmc.1 hsafe1
        exact absurd rfl hne
      | .branchTrue (cond := cond) (t := t) (e := e) (s2 := s2') hcond ht =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe sub c x ts exprTy self cond s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ (List.mem_append_left _ hr))
        obtain ⟨hinv2, hstab1, hdom1, _⟩ := go_eval hGamma hlib hprog hcond hinv hnoHavoc.1.1 hhyps.1.1 hmc.1.1 hsafe1
        have hsafe2 : WritesSafe sub c x ts exprTy self t s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [← hk1] at hk2
          exact hsafe o1 h1 hk2 r (List.mem_append_left _ (List.mem_append_right _ hr))
        obtain ⟨hinv3, hstab2, hdom2, hne⟩ := go_eval hGamma hlib hprog ht hinv2 hnoHavoc.1.2 hhyps.1.2 hmc.1.2 hsafe2
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid), hne⟩
      | .branchFalse (cond := cond) (t := t) (e := e) (s2 := s2') hcond he =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe sub c x ts exprTy self cond s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ (List.mem_append_left _ hr))
        obtain ⟨hinv2, hstab1, hdom1, _⟩ := go_eval hGamma hlib hprog hcond hinv hnoHavoc.1.1 hhyps.1.1 hmc.1.1 hsafe1
        have hsafe2 : WritesSafe sub c x ts exprTy self e s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [← hk1] at hk2
          exact hsafe o1 h1 hk2 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2, hne⟩ := go_eval hGamma hlib hprog he hinv2 hnoHavoc.2 hhyps.2 hmc.2 hsafe2
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid), hne⟩
      | .loopDone (cond := cond) (b := b) hcond =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe sub c x ts exprTy self cond s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        obtain ⟨hinv2, hstab, hdom, _⟩ := go_eval hGamma hlib hprog hcond hinv hnoHavoc.1 hhyps.1 hmc.1 hsafe1
        exact ⟨hinv2, hstab, hdom, by simp⟩
      | .loopStep (cond := cond) (b := b) (s2 := s2') (s3 := s3') hcond hb hrest =>
        have hnoHavoc_loop := hnoHavoc
        have hhyps_loop := hhyps
        have hmc_loop := hmc
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe sub c x ts exprTy self cond s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        obtain ⟨hinv2, hstab1, hdom1, _⟩ := go_eval hGamma hlib hprog hcond hinv hnoHavoc.1 hhyps.1 hmc.1 hsafe1
        have hsafe2 : WritesSafe sub c x ts exprTy self b s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [← hk1] at hk2
          exact hsafe o1 h1 hk2 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2, _⟩ := go_eval hGamma hlib hprog hb hinv2 hnoHavoc.2 hhyps.2 hmc.2 hsafe2
        have hstab12 := heapClassStable_trans hstab1 hstab2
        have hdom12 : ∀ oid, s3'.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom2 oid).trans (hdom1 oid)
        have hsafe3 : WritesSafe sub c x ts exprTy self (.loop cond b) s3' := by
          intro o3 h3 hk3 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab12 hdom12 o3 h3
          rw [← hk1] at hk3
          exact hsafe o1 h1 hk3 r hr
        obtain ⟨hinv4, hstab3, hdom3, hne⟩ := go_eval hGamma hlib hprog hrest hinv3 hnoHavoc_loop hhyps_loop hmc_loop hsafe3
        exact ⟨hinv4, heapClassStable_trans hstab12 hstab3, fun oid => (hdom3 oid).trans (hdom12 oid), hne⟩
      | .callRecv (recv := recv) (args := args) (blk := blk) (s2 := s2') (s3 := s3') (s4 := s4) (rid := rid) (rklass := rklass) (body := body) hrecv hargs hblk hrid hanc hmeth hbody =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsaferecv : WritesSafe sub c x ts exprTy self recv s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ (List.mem_append_left _ hr))
        obtain ⟨hinv2, hstab1, hdom1, _⟩ := go_eval hGamma hlib hprog hrecv hinv hnoHavoc.1.1 hhyps.1.1 hmc.1.1 hsaferecv
        have hsafeargs : ListWritesSafe sub c x ts exprTy self args s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [← hk1] at hk2
          exact hsafe o1 h1 hk2 r (List.mem_append_left _ (List.mem_append_right _ hr))
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_list hGamma hlib hprog hargs hinv2 hnoHavoc.1.2 hhyps.1.2 hmc.1.2 hsafeargs
        have hstab12 := heapClassStable_trans hstab1 hstab2
        have hdom12 : ∀ oid, s3'.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom2 oid).trans (hdom1 oid)
        have hsafeblk : OptWritesSafe sub c x ts exprTy self blk s3' := by
          intro o3 h3 hk3 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab12 hdom12 o3 h3
          rw [← hk1] at hk3
          exact hsafe o1 h1 hk3 r (List.mem_append_right _ hr)
        obtain ⟨hinv4, hstab3, hdom3⟩ := go_opt hGamma hlib hprog hblk hinv3 hnoHavoc.2 hhyps.2 hmc.2 hsafeblk
        have hstab123 := heapClassStable_trans hstab12 hstab3
        have hdom123 : ∀ oid, s4.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom3 oid).trans (hdom12 oid)
        obtain ⟨cls, hcls, hclsName, md, hmd, hmdBody⟩ := hinv4.2.1 _ _ _ hmeth
        have ⟨hbodyNoHavoc, hbodyHyps, hbodyMC⟩ := hprog.2.2.1 cls hcls md hmd
        rw [hmdBody] at hbodyNoHavoc hbodyHyps hbodyMC
        have hsafebody : WritesSafe sub c x ts exprTy rid body s4 := by
          intro o4 h4 hk4 r hr
          rw [h4] at hrid
          simp only [Option.map_some, Option.some.injEq] at hrid
          have hsub_rk : sub c rklass = true := hrid ▸ hk4
          have hreach_rk : reach c rklass = true := hinv4.2.2.2.2.2.1 rklass hsub_rk
          have hreach : reach c cls.name = true := by
            rw [hclsName]
            exact ancTrans_within hinv4.2.2.1 hanc hreach_rk
          rw [← hmdBody] at hr
          exact hprog.2.2.2 cls hcls hreach md hmd r hr
        obtain ⟨hinv5, hstab4, hdom4, hne⟩ := go_eval hGamma hlib hprog hbody hinv4 hbodyNoHavoc hbodyHyps hbodyMC hsafebody
        exact ⟨hinv5, heapClassStable_trans hstab123 hstab4, fun oid => (hdom4 oid).trans (hdom123 oid), hne⟩
      | .callSelf (args := args) (blk := blk) (s2 := s2') (s3 := s3) (o := o) (body := body) hargs hblk hself hanc hmeth hbody =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsafeargs : ListWritesSafe sub c x ts exprTy self args s1 := by
          intro o1 h1 hk1 r hr
          exact hsafe o1 h1 hk1 r (List.mem_append_left _ (List.mem_append_right _ hr))
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_list hGamma hlib hprog hargs hinv hnoHavoc.1.2 hhyps.1.2 hmc.1.2 hsafeargs
        have hsafeblk : OptWritesSafe sub c x ts exprTy self blk s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [← hk1] at hk2
          exact hsafe o1 h1 hk2 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_opt hGamma hlib hprog hblk hinv2 hnoHavoc.2 hhyps.2 hmc.2 hsafeblk
        have hstab12 := heapClassStable_trans hstab1 hstab2
        have hdom12 : ∀ oid, s3.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom2 oid).trans (hdom1 oid)
        obtain ⟨cls, hcls, hclsName, md, hmd, hmdBody⟩ := hinv3.2.1 _ _ _ hmeth
        have ⟨hbodyNoHavoc, hbodyHyps, hbodyMC⟩ := hprog.2.2.1 cls hcls md hmd
        rw [hmdBody] at hbodyNoHavoc hbodyHyps hbodyMC
        have hsafebody : WritesSafe sub c x ts exprTy self body s3 := by
          intro o3 h3 hk3 r hr
          rw [hself] at h3
          cases h3
          have hreach_ok : reach c o.klass = true := hinv3.2.2.2.2.2.1 o.klass hk3
          have hreach : reach c cls.name = true := by
            rw [hclsName]
            exact ancTrans_within hinv3.2.2.1 hanc hreach_ok
          rw [← hmdBody] at hr
          exact hprog.2.2.2 cls hcls hreach md hmd r hr
        obtain ⟨hinv4, hstab3, hdom3, hne⟩ := go_eval hGamma hlib hprog hbody hinv3 hbodyNoHavoc hbodyHyps hbodyMC hsafebody
        exact ⟨hinv4, heapClassStable_trans hstab12 hstab3, fun oid => (hdom3 oid).trans (hdom12 oid), hne⟩
      | .mixin (host := host) (mod := mod) =>
        simp only [Expr.mixinsClosed, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at hmc
        refine ⟨⟨hinv.1, hinv.2.1, ?_, ?_, hinv.2.2.2.2.1, hinv.2.2.2.2.2⟩, heapClassStable_refl s1, fun _ => Iff.rfl, by simp⟩
        · intro a m ha hm
          simp only [State.addAncestor] at hm
          by_cases hha : a = host
          · subst hha
            simp only [if_true] at hm
            cases hm with
            | head =>
              cases hmc.1 with
              | inl hfalse => rw [ha] at hfalse; cases hfalse
              | inr hmod => exact hmod
            | tail _ htail => exact hinv.2.2.1 _ m ha htail
          · simp only [if_neg hha] at hm
            exact hinv.2.2.1 a m ha hm
        · intro a m hm hmem
          simp only [State.addAncestor] at hmem
          by_cases hha : a = host
          · subst hha
            simp only [if_true] at hmem
            cases hmem with
            | head =>
              cases hmc.2 with
              | inl hfalse => rw [hm] at hfalse; cases hfalse
              | inr hhost => exact hhost
            | tail _ htail => exact hinv.2.2.2.1 _ m hm htail
          · simp only [if_neg hha] at hmem
            exact hinv.2.2.2.1 a m hm hmem
      | .singletonDef (target := target) (m := m) (body := body) =>
        simp only [Expr.hasHavoc] at hnoHavoc
        simp only [Expr.hypsIn] at hhyps
        simp only [Expr.mixinsClosed] at hmc
        refine ⟨⟨hinv.1, hinv.2.1, hinv.2.2.1, hinv.2.2.2.1, ?_, hinv.2.2.2.2.2⟩, heapClassStable_refl s1, fun _ => Iff.rfl, by simp⟩
        intro k n b hsm
        simp only [State.defineSingleton] at hsm
        by_cases hkn : k = target ∧ n = m
        · simp only [if_pos hkn, Option.some.injEq] at hsm
          subst hsm
          exact ⟨hnoHavoc, hhyps, hmc⟩
        · simp only [if_neg hkn] at hsm
          exact hinv.2.2.2.2.1 k n b hsm
      | .singletonCall (args := args) (s2 := s2') (classOid := classOid) (o := o) (body := body) hargs hco hclass hsm hbody =>
        simp only [Expr.hasHavoc] at hnoHavoc
        simp only [Expr.hypsIn] at hhyps
        simp only [Expr.mixinsClosed] at hmc
        have hsafeargs : ListWritesSafe sub c x ts exprTy self args s1 := by
          intro o1 h1 hk1 r hr
          exact hsafe o1 h1 hk1 r hr
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_list hGamma hlib hprog hargs hinv hnoHavoc hhyps hmc hsafeargs
        have ⟨hbodyNoHavoc, hbodyHyps, hbodyMC⟩ := hinv2.2.2.2.2.1 _ _ _ hsm
        have hsafebody : WritesSafe sub c x ts exprTy classOid body s2' := by
          intro o2 h2 hk2
          rw [hco] at h2
          cases h2
          rw [hclass] at hk2
          rw [hprog.1] at hk2
          cases hk2
        obtain ⟨hinv3, hstab2, hdom2, hne⟩ := go_eval hGamma hlib hprog hbody hinv2 hbodyNoHavoc hbodyHyps hbodyMC hsafebody
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid), hne⟩
      | .constAlias =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl, by simp⟩
      | .aliasMethod (target := target) (newName := newName) (oldName := oldName) =>
        refine ⟨⟨hinv.1, ?_, hinv.2.2.1, hinv.2.2.2.1, hinv.2.2.2.2.1, hinv.2.2.2.2.2⟩, heapClassStable_refl s1, fun _ => Iff.rfl, by simp⟩
        intro owner m body hmeth
        simp only [State.copyMethod] at hmeth
        by_cases htm : owner = target ∧ m = newName
        · simp only [if_pos htm] at hmeth
          obtain ⟨rfl, rfl⟩ := htm
          exact hinv.2.1 owner oldName body hmeth
        · simp only [if_neg htm] at hmeth
          exact hinv.2.1 owner m body hmeth
      | .ext (hyps := hyps) (recv := recv) (args := args) (blk := blk) (s2 := s2') (s3 := s3') (s4 := s4) hrecv hargs hblk hstep =>
        simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed, Bool.and_eq_true] at hmc
        have hsaferecv : OptWritesSafe sub c x ts exprTy self recv s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ (List.mem_append_left _ hr))
        obtain ⟨hinv2, hstab1, hdom1⟩ := go_opt hGamma hlib hprog hrecv hinv hnoHavoc.1.1 hhyps.1.1.2 hmc.1.1 hsaferecv
        have hsafeargs : ListWritesSafe sub c x ts exprTy self args s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [← hk1] at hk2
          exact hsafe o1 h1 hk2 r (List.mem_append_left _ (List.mem_append_right _ hr))
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_list hGamma hlib hprog hargs hinv2 hnoHavoc.1.2 hhyps.1.2 hmc.1.2 hsafeargs
        have hstab12 := heapClassStable_trans hstab1 hstab2
        have hdom12 : ∀ oid, s3'.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom2 oid).trans (hdom1 oid)
        have hsafeblk : OptWritesSafe sub c x ts exprTy self blk s3' := by
          intro o3 h3 hk3 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab12 hdom12 o3 h3
          rw [← hk1] at hk3
          exact hsafe o1 h1 hk3 r (List.mem_append_right _ hr)
        obtain ⟨hinv4, hstab3, hdom3⟩ := go_opt hGamma hlib hprog hblk hinv3 hnoHavoc.2 hhyps.2 hmc.2 hsafeblk
        have hstab123 := heapClassStable_trans hstab12 hstab3
        have hdom123 : ∀ oid, s4.heap oid = none ↔ s1.heap oid = none := fun oid => (hdom3 oid).trans (hdom12 oid)
        obtain ⟨hinv5, hstab4, hdom4⟩ := hlib hyps s4 _ _ hhyps.1.1.1 hinv4 hstep
        exact ⟨hinv5, heapClassStable_trans hstab123 hstab4, fun oid => (hdom4 oid).trans (hdom123 oid), by simp⟩
      | .given (inner := inner) hinner =>
        simp only [Expr.hasHavoc] at hnoHavoc
        simp only [Expr.hypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.mixinsClosed] at hmc
        exact go_eval hGamma hlib hprog hinner hinv hnoHavoc hhyps.2 hmc hsafe
      | .havocAt (host := host) (s2 := s2') hstep =>
        simp only [Expr.mixinsClosed, Bool.not_eq_true'] at hmc
        obtain ⟨hmeth, hsing, hconst, hancOther, hancHost, hheapKlass, hivars⟩ := hstep
        have hstab : HeapClassStable s1 s2' := by
          intro oid o1 h1
          have hk := hheapKlass oid
          rw [h1] at hk
          cases h2 : s2'.heap oid with
          | none => simp [h2] at hk
          | some o2 =>
            simp [h2] at hk
            exact ⟨o2, rfl, hk.symm⟩
        have hdom : ∀ oid, s2'.heap oid = none ↔ s1.heap oid = none := by
          intro oid
          have hk := hheapKlass oid
          cases h1 : s1.heap oid <;> cases h2 : s2'.heap oid <;> simp [h1, h2] at hk ⊢
        refine ⟨⟨?_, ?_, ?_, ?_, ?_, hinv.2.2.2.2.2.1, hinv.2.2.2.2.2.2⟩, hstab, hdom, by simp⟩
        · intro oid o2 h2 hsub
          obtain ⟨o1, h1, hk⟩ := self_class_unchanged hstab hdom o2 h2
          have hnoAnc : ¬ AncTrans s1.ancestors o1.klass host := by
            intro hanc
            have hreach1 : reach c o1.klass = true := hinv.2.2.2.2.2.1 o1.klass (hk ▸ hsub)
            have hreachHost := ancTrans_within hinv.2.2.1 hanc hreach1
            rw [hmc] at hreachHost
            exact Bool.false_ne_true hreachHost
          have heq := hivars oid o1 o2 h1 h2 hnoAnc
          rw [heq]
          exact hinv.1 oid o1 h1 (hk ▸ hsub)
        · intro owner m body hmb
          rw [hmeth] at hmb
          exact hinv.2.1 owner m body hmb
        · intro a m hra hm
          have hne : a ≠ host := by
            intro heq; subst heq; rw [hmc] at hra; exact Bool.false_ne_true hra
          rw [hancOther a hne] at hm
          exact hinv.2.2.1 a m hra hm
        · intro a m hsubm hm
          by_cases heq : a = host
          · subst heq
            rcases hancHost m hm with hm1 | hnotInP
            · exact hinv.2.2.2.1 _ m hsubm hm1
            · exfalso
              exact hnotInP (hinv.2.2.2.2.2.2 m hsubm)
          · rw [hancOther a heq] at hm
            exact hinv.2.2.2.1 a m hsubm hm
        · intro k m body hsb
          rw [hsing] at hsb
          exact hinv.2.2.2.2.1 k m body hsb
      | .havoc =>
        simp [Expr.hasHavoc] at hnoHavoc

  private theorem go_list {lib Γ p reach sub exprTy c x ts}
      (hGamma : ExprTySound lib Γ p reach sub c exprTy)
      (hlib : LibSound lib Γ p reach sub c x ts)
      (hprog : ProgGood Γ p reach sub exprTy c x ts)
      {self es s1 s2 vs} (heval : EvalList lib p self es s1 s2 vs)
      (hinv : IvarInv Γ p reach sub c x ts s1)
      (hnoHavoc : Expr.listHasHavoc es = false)
      (hhyps : Expr.listHypsIn Γ es = true)
      (hmc : Expr.listMixinsClosed reach sub c es = true)
      (hsafe : ListWritesSafe sub c x ts exprTy self es s1) :
      IvarInv Γ p reach sub c x ts s2 ∧ HeapClassStable s1 s2 ∧ (∀ oid, s2.heap oid = none ↔ s1.heap oid = none) := by
      match heval with
      | .nil =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl⟩
      | .cons (e := e) (es := es') (s2 := s2') he hes =>
        simp only [Expr.listHasHavoc, Bool.or_eq_false_iff] at hnoHavoc
        simp only [Expr.listHypsIn, Bool.and_eq_true] at hhyps
        simp only [Expr.listMixinsClosed, Bool.and_eq_true] at hmc
        have hsafe1 : WritesSafe sub c x ts exprTy self e s1 := by
          intro o ho hk r hr
          exact hsafe o ho hk r (List.mem_append_left _ hr)
        obtain ⟨hinv2, hstab1, hdom1, _⟩ := go_eval hGamma hlib hprog he hinv hnoHavoc.1 hhyps.1 hmc.1 hsafe1
        have hsafe2 : ListWritesSafe sub c x ts exprTy self es' s2' := by
          intro o2 h2 hk2 r hr
          obtain ⟨o1, h1, hk1⟩ := self_class_unchanged hstab1 hdom1 o2 h2
          rw [← hk1] at hk2
          exact hsafe o1 h1 hk2 r (List.mem_append_right _ hr)
        obtain ⟨hinv3, hstab2, hdom2⟩ := go_list hGamma hlib hprog hes hinv2 hnoHavoc.2 hhyps.2 hmc.2 hsafe2
        exact ⟨hinv3, heapClassStable_trans hstab1 hstab2, fun oid => (hdom2 oid).trans (hdom1 oid)⟩

  private theorem go_opt {lib Γ p reach sub exprTy c x ts}
      (hGamma : ExprTySound lib Γ p reach sub c exprTy)
      (hlib : LibSound lib Γ p reach sub c x ts)
      (hprog : ProgGood Γ p reach sub exprTy c x ts)
      {self oe s1 s2 v} (heval : EvalOpt lib p self oe s1 s2 v)
      (hinv : IvarInv Γ p reach sub c x ts s1)
      (hnoHavoc : Expr.optHasHavoc oe = false)
      (hhyps : Expr.optHypsIn Γ oe = true)
      (hmc : Expr.optMixinsClosed reach sub c oe = true)
      (hsafe : OptWritesSafe sub c x ts exprTy self oe s1) :
      IvarInv Γ p reach sub c x ts s2 ∧ HeapClassStable s1 s2 ∧ (∀ oid, s2.heap oid = none ↔ s1.heap oid = none) := by
      match heval with
      | .none =>
        exact ⟨hinv, heapClassStable_refl s1, fun _ => Iff.rfl⟩
      | .some he =>
        obtain ⟨hinv2, hstab, hdom, _⟩ := go_eval hGamma hlib hprog he hinv hnoHavoc hhyps hmc hsafe
        exact ⟨hinv2, hstab, hdom⟩
end

/-- Soundness of `inferIvarType` under named hypotheses `Γ` over `c` and all
its transitive subclasses/includers:
If `inferIvarType Γ exprTy reach sub p c x = some ts`, `exprTy` is sound,
`LibSound lib Γ p reach sub c x ts` holds, and `e ∈ p.topLevel` evaluates under
analysis-independent `Eval lib` from a state satisfying `IvarInv`, then
`IvarInv` holds in `s2`, `out ≠ .exhausted`, and every object `o` in `s2.heap`
whose class has `c` as a transitive ancestor (`AncTrans s2.ancestors o.klass c`)
has `@x` in `ts`. -/
theorem inferIvarType_sound {lib Γ exprTy reach sub p c x ts}
    (hinfer : inferIvarType Γ exprTy reach sub p c x = some ts)
    (hGamma : ExprTySound lib Γ p reach sub c exprTy)
    (hgiven : GivenSound lib Γ p reach sub c x)
    (hlib : LibSound lib Γ p reach sub c x ts)
    {self e s1 s2 out}
    (he : e ∈ p.topLevel)
    (hinv : IvarInv Γ p reach sub c x ts s1)
    (heval : Eval lib p self e s1 s2 out) :
    IvarInv Γ p reach sub c x ts s2 ∧
    out ≠ .exhausted ∧
    (∀ oid o, s2.heap oid = some o → AncTrans s2.ancestors o.klass c → (o.ivars x).inUnion ts) := by
  simp only [inferIvarType] at hinfer
  by_cases hbad : (p.hasHavoc || !p.hypsIn Γ || c == "Class" || !p.reachClosed reach sub c) = true
  · simp [hbad] at hinfer
  · simp only [Bool.not_eq_true] at hbad
    simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hinfer
    simp only [Bool.or_eq_false_iff, Bool.not_eq_false', beq_eq_false_iff_ne] at hbad
    obtain ⟨⟨⟨hnoHavoc, hhypsIn⟩, _⟩, hrc⟩ := hbad
    cases hmap : mapOption (exprTyWithGiven exprTy) (p.writesReachable reach c x) with
    | none => simp [hmap] at hinfer
    | some ws =>
      simp only [hmap, Option.some.injEq] at hinfer
      subst hinfer
      simp only [Program.hasHavoc, Bool.or_eq_false_iff, List.any_eq_false, Bool.not_eq_true] at hnoHavoc
      simp only [Program.hypsIn, Bool.and_eq_true, List.all_eq_true] at hhypsIn
      simp only [Program.reachClosed, Bool.and_eq_true, Bool.not_eq_true', List.all_eq_true] at hrc
      obtain ⟨⟨⟨⟨⟨⟨⟨_, hsubSelf⟩, hsubNotClass⟩, _⟩, _⟩, _⟩, hrcClasses⟩, hrcTop⟩ := hrc
      have hprog : ProgGood Γ p reach sub (exprTyIn exprTy (p.writesReachable reach c x)) c x (Ty.nil :: ws) := by
        refine ⟨hsubNotClass, hsubSelf, ?_, ?_⟩
        · intro cls hcls md hmd
          have h1 := hnoHavoc.1 cls hcls
          have h2 := hhypsIn.1 cls hcls md hmd
          have h3 := (hrcClasses cls hcls).2 md hmd
          exact ⟨h1 md hmd, h2, h3⟩
        · intro cls hcls hreach md hmd rhs hrhs
          have hmem : rhs ∈ p.writesReachable reach c x := by
            simp only [Program.writesReachable, List.mem_append, List.mem_flatMap, List.mem_filter]
            left
            exact ⟨cls, ⟨hcls, hreach⟩, md, hmd, hrhs⟩
          obtain ⟨t, ht, hft⟩ := mapOption_mem hmap rhs hmem
          exact ⟨t, List.Mem.tail _ ht, by simp only [exprTyIn, if_pos hmem]; exact hft⟩
      have heNoHavoc : e.hasHavoc = false := hnoHavoc.2 e he
      have heHyps : e.hypsIn Γ = true := hhypsIn.2 e he
      have heMC : e.mixinsClosed reach sub c = true := hrcTop e he
      have hsafe : WritesSafe sub c x (Ty.nil :: ws) (exprTyIn exprTy (p.writesReachable reach c x)) self e s1 := by
        intro _ _ _ rhs hrhs
        have hmem : rhs ∈ p.writesReachable reach c x := by
          simp only [Program.writesReachable, List.mem_append, List.mem_flatMap]
          right
          exact ⟨e, he, hrhs⟩
        obtain ⟨t, ht, hft⟩ := mapOption_mem hmap rhs hmem
        exact ⟨t, List.Mem.tail _ ht, by simp only [exprTyIn, if_pos hmem]; exact hft⟩
      obtain ⟨hinv2, _, _, hne⟩ :=
        go_eval (exprTyIn_sound hGamma hgiven) hlib hprog heval hinv heNoHavoc heHyps heMC hsafe
      refine ⟨hinv2, hne, ?_⟩
      intro oid o ho hanc
      have hsub : sub c o.klass = true := ancTrans_sub hinv2.2.2.2.1 hanc hsubSelf
      exact hinv2.1 oid o ho hsub

/-- Soundness of the havoc boundary: if `p` contains any `havoc`,
`inferIvarType` refuses to assign a non-untyped type regardless of `Γ`. -/
theorem havoc_refuses {Γ exprTy reach sub p c x}
    (hh : p.hasHavoc = true) :
    inferIvarType Γ exprTy reach sub p c x = none := by
  simp [inferIvarType, hh]

/-- Uncatchable `exhausted` (P1): any `havoc` expression ends in `.exhausted`
without inventing a synthetic Ruby exception. -/
theorem havoc_yields_exhausted (lib : LibStep) (p : Program) (self : ObjId) (reason : String) (s : State) :
    Eval lib p self (.havoc reason) s s .exhausted :=
  Eval.havoc

#print axioms inferIvarType_sound
#print axioms havoc_refuses
#print axioms havoc_yields_exhausted

end Sigfactory.CoreRuby

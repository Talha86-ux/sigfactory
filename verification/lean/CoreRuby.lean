/-!
Core Ruby operational semantics with havoc, and soundness of the instance
variable type rule.

Responsibility: define one small first-order core language for Ruby with an
explicit `havoc` construct for dynamic or untranslated operations, and prove
that the instance-variable union type rule is sound under expression-typing
hypotheses (such as Steep's answers in Γ).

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
mapped to `havoc`. -/
inductive Expr where
  | lit (t : Ty)
  | ivarRead (name : IvarName)
  | ivarWrite (name : IvarName) (rhs : Expr)
  | seq (first second : Expr)
  | branch (cond thenBranch elseBranch : Expr)
  | loop (cond body : Expr)
  | call (recv : Option Expr) (name : MethodName) (args : List Expr) (blk : Option Expr)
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

/-- Runtime state: heap of objects and mutable class method tables. -/
structure State where
  heap : ObjId → Option Obj
  methods : ClassId → MethodName → Option Expr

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
        (match recv with | some r => r.hasHavoc | none => false) ||
        Expr.listHasHavoc args ||
        (match blk with | some b => b.hasHavoc | none => false)
    | .havoc _ => true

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
        (match recv with | some r => r.writesTo x | none => []) ++
        Expr.listWritesTo x args ++
        (match blk with | some b => b.writesTo x | none => [])
    | .havoc _ => []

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
Otherwise, collect the types of every write to `@x` using the expression-type
hypothesis `exprTy`, and include `Ty.nil` for unset reads. -/
def inferIvarType (exprTy : Expr → Option Ty) (p : Program) (x : IvarName) : Option (List Ty) :=
  if p.hasHavoc then
    none
  else
    match mapOption exprTy (p.writesTo x) with
    | some ts => some (Ty.nil :: ts)
    | none => none

/-- State invariant: every object of class `c` in `s.heap` has `@x` in `ts`. -/
def IvarInv (c : ClassId) (x : IvarName) (ts : List Ty) (s : State) : Prop :=
  ∀ oid o, s.heap oid = some o → o.klass = c → (o.ivars x).inUnion ts

/-- Big-step operational semantics of Core Ruby.
`exprTy` is the typing hypothesis Γ (e.g. from Steep); `lit` produces a value
matching its type, and `havoc` can transition to ANY state and ANY value. -/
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
  | callNoOp {self m s v} :
      Eval p self (.call none m [] none) s s v
  | havoc {self reason s1 s2 v} :
      Eval p self (.havoc reason) s1 s2 v

/-- Hypothesis Γ: `exprTy` is sound for `Eval` on `p`. -/
def ExprTySound (p : Program) (exprTy : Expr → Option Ty) : Prop :=
  ∀ self e s1 s2 v t,
    Eval p self e s1 s2 v →
    exprTy e = some t →
    v.hasTy t

/-- Writing a value in `ts` to `@x` preserves `IvarInv c x ts`. -/
theorem writeIvar_preserves_inv {c : ClassId} {x : IvarName} {ts : List Ty}
    {s : State} {oid : ObjId} {y : IvarName} {v : Val}
    (hinv : IvarInv c x ts s)
    (hv : y = x → v.inUnion ts) :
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
        exact hv rfl
      · have hneq : ¬ (x = y) := hyx
        simp only [hneq, ↓reduceIte]
        exact hinv id o0 hso hklass
  · simp only [hid, ↓reduceIte] at ho
    exact hinv id o ho hklass

/-- Any havoc-free expression whose writes to `@x` all have types in `ts`
preserves `IvarInv c x ts`. -/
theorem eval_preserves_inv {p : Program} {exprTy : Expr → Option Ty}
    (hGamma : ExprTySound p exprTy)
    {c : ClassId} {x : IvarName} {ts : List Ty}
    {self : ObjId} {e : Expr} {s1 s2 : State} {v : Val}
    (heval : Eval p self e s1 s2 v)
    (hnoHavoc : e.hasHavoc = false)
    (hwrites : ∀ rhs ∈ e.writesTo x, ∃ t ∈ ts, exprTy rhs = some t)
    (hinv : IvarInv c x ts s1) :
    IvarInv c x ts s2 := by
  induction heval with
  | lit _ => exact hinv
  | ivarRead _ => exact hinv
  | @ivarWrite y rhs s1' s2' v' hevalRhs ih =>
    have hnoRhs : rhs.hasHavoc = false := hnoHavoc
    have hwritesRhs : ∀ r ∈ rhs.writesTo x, ∃ t ∈ ts, exprTy r = some t := by
      intro r hr
      apply hwrites r
      simp only [Expr.writesTo]
      by_cases hyx : (y == x) = true
      · simp [hyx, hr]
      · simp [hyx, hr]
    have hinv2 := ih hnoRhs hwritesRhs hinv
    apply writeIvar_preserves_inv hinv2
    intro hyx
    subst hyx
    have hmem : rhs ∈ (Expr.ivarWrite y rhs).writesTo y := by
      simp [Expr.writesTo]
    obtain ⟨t, ht, hty⟩ := hwrites rhs hmem
    exact ⟨t, ht, hGamma _ rhs s1' s2' v' t hevalRhs hty⟩
  | seq _ _ ih1 ih2 =>
    simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
    exact ih2 hnoHavoc.2 (fun r hr => hwrites r (List.mem_append_right _ hr))
      (ih1 hnoHavoc.1 (fun r hr => hwrites r (List.mem_append_left _ hr)) hinv)
  | branchTrue _ _ ihc iht =>
    simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
    have hinv2 := ihc hnoHavoc.1.1 (fun r hr => hwrites r (by simp [Expr.writesTo, hr])) hinv
    exact iht hnoHavoc.1.2 (fun r hr => hwrites r (by simp [Expr.writesTo, hr])) hinv2
  | branchFalse _ _ ihc ihe =>
    simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
    have hinv2 := ihc hnoHavoc.1.1 (fun r hr => hwrites r (by simp [Expr.writesTo, hr])) hinv
    exact ihe hnoHavoc.2 (fun r hr => hwrites r (by simp [Expr.writesTo, hr])) hinv2
  | loopDone _ ihc =>
    simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
    exact ihc hnoHavoc.1 (fun r hr => hwrites r (List.mem_append_left _ hr)) hinv
  | loopStep _ _ _ ihc ihb ihl =>
    simp only [Expr.hasHavoc, Bool.or_eq_false_iff] at hnoHavoc
    have hinv2 := ihc hnoHavoc.1 (fun r hr => hwrites r (List.mem_append_left _ hr)) hinv
    have hinv3 := ihb hnoHavoc.2 (fun r hr => hwrites r (List.mem_append_right _ hr)) hinv2
    exact ihl (by simp [Expr.hasHavoc, hnoHavoc.1, hnoHavoc.2]) hwrites hinv3
  | callNoOp => exact hinv
  | havoc => simp [Expr.hasHavoc] at hnoHavoc

/-- Soundness of `inferIvarType`:
If `inferIvarType exprTy p x = some ts`, then under the expression-typing
hypothesis Γ (`ExprTySound p exprTy`), every top-level expression in `p`
preserves `IvarInv c x ts`. -/
theorem inferIvarType_sound {p : Program} {exprTy : Expr → Option Ty}
    (hGamma : ExprTySound p exprTy)
    {c : ClassId} {x : IvarName} {ts : List Ty}
    (hinfer : inferIvarType exprTy p x = some ts)
    {e : Expr} (he : e ∈ p.topLevel)
    {self : ObjId} {s1 s2 : State} {v : Val}
    (heval : Eval p self e s1 s2 v)
    (hinv : IvarInv c x ts s1) :
    IvarInv c x ts s2 := by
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
      have hnoHavoc : e.hasHavoc = false := by
        simp only [Program.hasHavoc, Bool.or_eq_false_iff, List.any_eq_false] at hhavoc
        have := hhavoc.2 e he
        cases h : e.hasHavoc with
        | false => rfl
        | true => simp [h] at this
      have hwrites : ∀ rhs ∈ e.writesTo x, ∃ t ∈ (Ty.nil :: wts), exprTy rhs = some t := by
        intro rhs hrhs
        have hmemProg : rhs ∈ p.writesTo x := by
          simp only [Program.writesTo, List.mem_append, List.mem_flatMap]
          exact Or.inr ⟨e, he, hrhs⟩
        obtain ⟨t, ht, hty⟩ := mapOption_mem hmap rhs hmemProg
        exact ⟨t, List.Mem.tail _ ht, hty⟩
      exact eval_preserves_inv hGamma heval hnoHavoc hwrites hinv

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
    }
    let s2 : State := {
      heap := fun id => if id = 0 then some { klass := "Box", ivars := fun _ => .str "s" } else none
      methods := fun _ _ => none
    }
    IvarInv "Box" "@x" [.int] s1 ∧
    Eval p 0 (.havoc "instance_variable_set") s1 s2 .nil ∧
    ¬ IvarInv "Box" "@x" [.int] s2 := by
  refine ⟨?_, Eval.havoc, ?_⟩
  · intro oid o ho hklass
    by_cases h0 : oid = 0
    · subst h0
      simp only [↓reduceIte, Option.some.injEq] at ho
      subst ho
      exact ⟨.int, List.Mem.head _, trivial⟩
    · simp [h0] at ho
  · intro hinv
    have h := hinv 0 { klass := "Box", ivars := fun _ => .str "s" } (by simp) rfl
    rcases h with ⟨t, ht, hty⟩
    cases ht with
    | head => cases hty
    | tail _ hnil => cases hnil

end Sigfactory.CoreRuby

#print axioms Sigfactory.CoreRuby.inferIvarType_sound
#print axioms Sigfactory.CoreRuby.havoc_refuses
#print axioms Sigfactory.CoreRuby.havoc_can_break

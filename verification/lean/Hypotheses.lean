/-!
Layered derivation under hypotheses.

A derived type is a conditional theorem: it holds when every hypothesis it
stands on holds. A hypothesis is a premise no one has proved, such as a
line of core RBS or a claim about a gem's method that a run observed. A type
derived for a lower layer is a lemma that the layers above use as a premise
in turn, so the hypotheses of a type are its own and those of every lemma
it reaches (its context, Γ).

`layered` is the soundness theorem: when every hypothesis in Γ holds, the
type is sound. `discharge` states it on the context the checker computes.
`withdrawExact` says that refuting hypotheses withdraws exactly the types
whose Γ holds one of them, and `kept` says that every type left standing is
still sound when only the refuted hypotheses fail. `needed` shows that a
type whose Γ holds a refuted hypothesis can be unsound, so withdrawing it
is not over-cautious.
-/

namespace Hypotheses

variable {Hyp : Type}

/-- The derivations of a run. Nodes are types (and the lemmas of lower
layers). `assumes` are a node's own hypotheses and `deps` the lemmas its
derivation uses; each lemma sits on a strictly lower layer. `rule` is the
local proof obligation: it grants nothing, it only says that the node is
sound when its own hypotheses hold and its lemmas are sound. -/
structure Graph (Hyp : Type) (holds : Hyp → Prop) where
  Sound : Nat → Prop
  assumes : Nat → List Hyp
  deps : Nat → List Nat
  layer : Nat → Nat
  lower : ∀ i, ∀ j ∈ deps i, layer j < layer i
  rule : ∀ i, (∀ h ∈ assumes i, holds h) → (∀ j ∈ deps i, Sound j) → Sound i

variable {holds : Hyp → Prop}

/-- `h` is in the context Γ of node `i`. -/
inductive InGamma (g : Graph Hyp holds) : Nat → Hyp → Prop
  | own : h ∈ g.assumes i → InGamma g i h
  | lemma : j ∈ g.deps i → InGamma g j h → InGamma g i h

/-- Layered soundness: a conditional theorem whose hypotheses all hold is
sound. -/
theorem layered (g : Graph Hyp holds) (i : Nat)
    (all : ∀ h, InGamma g i h → holds h) : g.Sound i := by
  suffices key : ∀ n i, g.layer i < n → (∀ h, InGamma g i h → holds h) → g.Sound i from
    key _ i (Nat.lt_succ_self _) all
  intro n
  induction n with
  | zero => intro i lt; exact absurd lt (Nat.not_lt_zero _)
  | succ n ih =>
    intro i lt all
    apply g.rule i
    · intro h mem
      exact all h (.own mem)
    · intro j mem
      apply ih j (Nat.lt_of_lt_of_le (g.lower i j mem) (Nat.le_of_lt_succ lt))
      intro h inj
      exact all h (.lemma mem inj)

/-- The context the checker computes. Fuel above the node's layer is
enough (`gamma_iff`). -/
def gamma (g : Graph Hyp holds) : Nat → Nat → List Hyp
  | 0, _ => []
  | n + 1, i => g.assumes i ++ (g.deps i).flatMap (gamma g n)

theorem gamma_iff (g : Graph Hyp holds) :
    ∀ n i, g.layer i < n → ∀ h, (h ∈ gamma g n i ↔ InGamma g i h) := by
  intro n
  induction n with
  | zero => intro i lt; exact absurd lt (Nat.not_lt_zero _)
  | succ n ih =>
    intro i lt h
    simp only [gamma, List.mem_append, List.mem_flatMap]
    constructor
    · rintro (own | ⟨j, mem, inj⟩)
      · exact .own own
      · have low := Nat.lt_of_lt_of_le (g.lower i j mem) (Nat.le_of_lt_succ lt)
        exact .lemma mem ((ih j low h).mp inj)
    · intro hin
      cases hin with
      | own own => exact .inl own
      | lemma mem inj =>
        have low := Nat.lt_of_lt_of_le (g.lower i _ mem) (Nat.le_of_lt_succ lt)
        exact .inr ⟨_, mem, (ih _ low h).mpr inj⟩

/-- Discharge: checking each hypothesis of the computed context makes the
type a theorem. -/
theorem discharge (g : Graph Hyp holds) (i : Nat)
    (all : ∀ h ∈ gamma g (g.layer i + 1) i, holds h) : g.Sound i :=
  layered g i fun h inj =>
    all h ((gamma_iff g _ i (Nat.lt_succ_self _) h).mpr inj)

variable [DecidableEq Hyp]

/-- A type is withdrawn when its computed context holds a refuted
hypothesis. -/
def withdrawn (g : Graph Hyp holds) (refuted : List Hyp) (i : Nat) : Bool :=
  (gamma g (g.layer i + 1) i).any (refuted.contains ·)

/-- Withdrawal is exact: a type is withdrawn if and only if its Γ holds a
refuted hypothesis. -/
theorem withdrawExact (g : Graph Hyp holds) (refuted : List Hyp) (i : Nat) :
    withdrawn g refuted i = true ↔ ∃ h ∈ refuted, InGamma g i h := by
  simp only [withdrawn, List.any_eq_true, List.contains_iff_mem]
  constructor
  · rintro ⟨h, mem, bad⟩
    exact ⟨h, bad, (gamma_iff g _ i (Nat.lt_succ_self _) h).mp mem⟩
  · rintro ⟨h, bad, inj⟩
    exact ⟨h, (gamma_iff g _ i (Nat.lt_succ_self _) h).mpr inj, bad⟩

/-- Every type left standing stays sound when the refuted hypotheses are
the only ones that fail. -/
theorem kept (g : Graph Hyp holds) (refuted : List Hyp)
    (rest : ∀ h, h ∉ refuted → holds h) (i : Nat)
    (standing : withdrawn g refuted i = false) : g.Sound i := by
  apply layered g i
  intro h inj
  apply rest h
  intro bad
  have : withdrawn g refuted i = true := (withdrawExact g refuted i).mpr ⟨h, bad, inj⟩
  rw [standing] at this
  cases this

/-- Refuting more hypotheses withdraws at least the same types. -/
theorem monotone (g : Graph Hyp holds) {r s : List Hyp} (sub : ∀ h ∈ r, h ∈ s)
    (i : Nat) (w : withdrawn g r i = true) : withdrawn g s i = true := by
  obtain ⟨h, bad, inj⟩ := (withdrawExact g r i).mp w
  exact (withdrawExact g s i).mpr ⟨h, sub h bad, inj⟩

end Hypotheses

namespace Hypotheses

/-- One hypothesis, one type that says no more than it. -/
def single (holds : Unit → Prop) : Graph Unit holds where
  Sound := fun _ => holds ()
  assumes := fun _ => [()]
  deps := fun _ => []
  layer := fun _ => 0
  lower := by intro i j mem; cases mem
  rule := by intro i own _; exact own () (List.mem_singleton_self _)

/-- Withdrawal is needed: when the hypothesis is refuted, the type that
stands on it is withdrawn and is in fact unsound. -/
theorem needed :
    withdrawn (single fun _ => False) [()] 0 = true ∧ ¬ (single fun _ => False).Sound 0 := by
  constructor
  · decide
  · intro h; exact h

end Hypotheses

#print axioms Hypotheses.layered
#print axioms Hypotheses.discharge
#print axioms Hypotheses.withdrawExact
#print axioms Hypotheses.kept
#print axioms Hypotheses.monotone
#print axioms Hypotheses.needed

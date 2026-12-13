-- A keyword call to a method that takes no keywords and does not say
-- `**nil` arrives as one extra positional Hash. `**nil` refuses the
-- keyword instead. Parameter extraction is external.
import Std

namespace Sigfactory.KeywordHash

structure Method where
  required : Nat
  most : Nat
  rest : Bool
  room : required ≤ most

inductive Keys where
  | none
  | required
  | optional

structure Overload where
  lower : Nat
  upper : Nat
  rest : Bool
  keys : Keys
  span : lower ≤ upper

def least (s : Overload) : Nat :=
  match s.keys with
  | .required => s.lower + 1
  | .none | .optional => s.lower

def allowed (s : Overload) : Nat :=
  match s.keys with
  | .none => s.upper
  | .required | .optional => s.upper + 1

/-- The positional half of `refusals` once a keyword has become a Hash. -/
def gap (m : Method) (s : Overload) : Bool :=
  decide (least s < m.required) || (!m.rest && (s.rest || decide (m.most < allowed s)))

def callOk (s : Overload) (n : Nat) (keys : Bool) : Prop :=
  s.lower ≤ n ∧ (s.rest = true ∨ n ≤ s.upper) ∧
    match s.keys with
    | .none => keys = false
    | .required => keys = true
    | .optional => True

def seen (n : Nat) (keys : Bool) : Nat :=
  if keys then n + 1 else n

def takes (m : Method) (count : Nat) : Prop :=
  m.required ≤ count ∧ (m.rest = true ∨ count ≤ m.most)

def compatible (m : Method) (s : Overload) : Prop :=
  ∀ n keys, callOk s n keys → takes m (seen n keys)

def minimumKey : Keys → Bool
  | .required => true
  | .none | .optional => false

def maximumKey : Keys → Bool
  | .none => false
  | .required | .optional => true

theorem below (s : Overload) (n : Nat) (keys : Bool) (hc : callOk s n keys) :
    least s ≤ seen n keys := by
  rcases hc with ⟨hn, _, hk⟩
  cases hkeys : s.keys with
  | none =>
    cases hkb : keys with
    | false => unfold least seen; simp [hkeys, hkb]; omega
    | true => simp [hkeys, hkb] at hk
  | required =>
    cases hkb : keys with
    | true => unfold least seen; simp [hkeys, hkb]; omega
    | false => simp [hkeys, hkb] at hk
  | optional =>
    cases hkb : keys with
    | false => unfold least seen; simp [hkeys, hkb]; omega
    | true => unfold least seen; simp [hkeys, hkb]; omega

theorem above (s : Overload) (n : Nat) (keys : Bool) (hc : callOk s n keys)
    (hrest : s.rest = false) : seen n keys ≤ allowed s := by
  rcases hc with ⟨_, hup, hk⟩
  have hu : n ≤ s.upper := by
    rcases hup with hr | hu
    · simp [hrest] at hr
    · exact hu
  cases hkeys : s.keys with
  | none =>
    cases hkb : keys with
    | false => unfold allowed seen; simp [hkeys, hkb]; omega
    | true => simp [hkeys, hkb] at hk
  | required =>
    cases hkb : keys with
    | true => unfold allowed seen; simp [hkeys, hkb]; omega
    | false => simp [hkeys, hkb] at hk
  | optional =>
    cases hkb : keys with
    | false => unfold allowed seen; simp [hkeys, hkb]; omega
    | true => unfold allowed seen; simp [hkeys, hkb]; omega

theorem correct (m : Method) (s : Overload) :
    gap m s = false ↔ compatible m s := by
  constructor
  · intro h n keys hc
    have hneed : ¬ least s < m.required := by
      intro hlt
      have : gap m s = true := by simp [gap, hlt]
      simp [h] at this
    have hcap : m.rest = true ∨ (s.rest = false ∧ allowed s ≤ m.most) := by
      cases hr : m.rest
      · cases hs : s.rest
        · have hnot : ¬ m.most < allowed s := by
            intro hlt
            have : gap m s = true := by simp [gap, hr, hs, hlt]
            simp [h] at this
          exact Or.inr ⟨rfl, by omega⟩
        · have : gap m s = true := by simp [gap, hr, hs]
          simp [h] at this
      · exact Or.inl rfl
    refine ⟨by have := below s n keys hc; omega, ?_⟩
    rcases hcap with hr | ⟨hs, hbound⟩
    · exact Or.inl hr
    · exact Or.inr (by have := above s n keys hc hs; omega)
  · intro h
    cases hg : gap m s with
    | false => rfl
    | true =>
      unfold gap at hg
      have low : callOk s s.lower (minimumKey s.keys) := by
        unfold callOk
        refine ⟨Nat.le_refl _, Or.inr s.span, ?_⟩
        cases s.keys <;> simp [minimumKey]
      by_cases hleast : least s < m.required
      · have ht := h _ _ low
        have : seen s.lower (minimumKey s.keys) = least s := by
          unfold seen least minimumKey
          cases s.keys <;> simp
        simp [this, takes] at ht
        omega
      · simp [hleast] at hg
        have norest : m.rest = false := by
          cases hr : m.rest
          · rfl
          · simp [hr] at hg
        cases hs : s.rest
        · have hhigh : m.most < allowed s := by
            cases hd : decide (m.most < allowed s)
            · simp [norest, hs, hd] at hg
            · exact of_decide_eq_true hd
          have keys := maximumKey s.keys
          have hupper : callOk s s.upper keys := by
            unfold callOk
            refine ⟨s.span, Or.inr (Nat.le_refl _), ?_⟩
            cases s.keys <;> simp [keys, maximumKey]
          have ht := h _ _ hupper
          have : m.most < seen s.upper keys := by
            unfold seen allowed maximumKey at *
            cases s.keys <;> simp [keys] at hhigh ⊢ <;> omega
          simp [takes, norest] at ht
          omega
        · let n := max s.lower (m.most + 1)
          have hcall : callOk s n (minimumKey s.keys) := by
            unfold callOk
            refine ⟨Nat.le_max_left _ _, Or.inl hs, ?_⟩
            cases s.keys <;> simp [minimumKey]
          have ht := h _ _ hcall
          have : m.most < seen n (minimumKey s.keys) := by
            have hn : m.most + 1 ≤ n := Nat.le_max_right _ _
            unfold seen minimumKey
            cases s.keys <;> simp at hn ⊢ <;> omega
          simp [takes, norest] at ht
          omega

/-- `**nil` refuses a call exactly when that call has a keyword. -/
def nilGap (passes : Bool) : Bool := passes

theorem nil_correct (passes : Bool) :
    nilGap passes = false ↔ ∀ keys, (keys = true → passes = true) → keys = false := by
  cases passes with
  | false =>
    constructor
    · intro _ keys hk
      cases keys with
      | false => rfl
      | true => cases hk rfl
    · intro _; rfl
  | true =>
    constructor
    · intro h
      cases h
    · intro h
      cases h true (fun _ => rfl)

end Sigfactory.KeywordHash

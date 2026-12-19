/- What the reader of an attribute that names no column gives, for every
   application.

   The reader gives `type.cast(value)` of what was written last, and
   `Value#cast` gives nil for nil and `cast_value` for anything else.
   Integer's `cast_value` is `value.to_i rescue nil`, String's is a copy
   of a String and `value.to_s` of anything else, and Boolean's is nil
   for "" and `!FALSE_VALUES.include?(value)` else.

   The model keeps of a written value only what the casts read: whether
   it is nil, a String and whether it is empty, and the class that its
   own `to_i` and `to_s` give (none where `to_i` raises). Ruby's own
   classes give an Integer from `to_i` or raise, and a String from
   `to_s`; under that, each cast gives a value of its kind's class or nil
   (`cast_is_the_kind_or_nil`). An object whose own `to_i` gives another
   class makes the integer reader give that class
   (`an_own_to_i_breaks_the_integer_reader`), so that case is the
   contract's assumption on what a writer is called with. The boolean
   cast reads neither, and holds for every value
   (`boolean_is_bool_or_nil_for_every_value`). Ruby decodes the written
   readers of one run. -/
namespace Sigfactory.VirtualAttributes

/-- The kind of an attribute, and the class of a value; `other` is any
    class but those. -/
inductive Cls where
  | integer | string | boolean | other
  deriving DecidableEq, Repr

/-- What the casts read of a written value. -/
inductive Written where
  | nil
  | string (empty : Bool)
  /-- Any other value: the class its `to_i` gives (none where it
      raises), and the class its `to_s` gives. -/
  | value (toI : Option Cls) (toS : Cls)

/-- A value whose `to_i` and `to_s` are Ruby's own: `to_i` gives an
    Integer or raises, and `to_s` a String. -/
def Written.core : Written → Bool
  | .value toI toS => (toI = none || toI = some .integer) && toS = .string
  | _ => true

/-- The class of what the reader gives, none for nil. A String's `to_i`
    is Ruby's and gives an Integer. -/
def cast : Cls → Written → Option Cls
  | _, .nil => none
  | .integer, .string _ => some .integer
  | .integer, .value toI _ => toI
  | .string, .string _ => some .string
  | .string, .value _ toS => some toS
  | .boolean, .string true => none
  | .boolean, _ => some .boolean
  | .other, _ => none

theorem cast_is_the_kind_or_nil (kind : Cls) (written : Written) (core : written.core = true) :
    cast kind written = none ∨ cast kind written = some kind := by
  cases kind <;> cases written <;> simp_all [cast, Written.core]
  all_goals first
    | (rename_i empty; cases empty <;> simp)
    | (rename_i toI toS; rcases core with ⟨rfl | rfl, -⟩ <;> simp)

theorem boolean_is_bool_or_nil_for_every_value (written : Written) :
    cast .boolean written = none ∨ cast .boolean written = some .boolean := by
  cases written with
  | nil => simp [cast]
  | string empty => cases empty <;> simp [cast]
  | value => simp [cast]

theorem an_own_to_i_breaks_the_integer_reader :
    cast .integer (.value (some .other) .string) = some .other := rfl

/-- The checker `certify` asks about one run: each typed attribute's
    kind beside the class its written reader gives besides nil, with at
    least one attribute. -/
def agrees (rows : List (Cls × Cls)) : Bool :=
  !rows.isEmpty && rows.all (fun (kind, written) => kind != .other && written == kind)

theorem agrees_sound (rows : List (Cls × Cls)) (h : agrees rows = true) :
    rows ≠ [] ∧ ∀ row ∈ rows, row.1 ≠ .other ∧ row.2 = row.1 := by
  simp only [agrees, Bool.and_eq_true, Bool.not_eq_true', List.isEmpty_eq_false_iff, List.all_eq_true] at h
  refine ⟨h.1, fun row mem => ?_⟩
  have := h.2 row mem
  simp only [bne_iff_ne, ne_eq, beq_iff_eq] at this
  exact this

end Sigfactory.VirtualAttributes

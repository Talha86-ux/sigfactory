/- What `any_instance` gives, for every application.

   `Mocha::ClassMethods#any_instance` is
   `@any_instance ||= AnyInstance.new(self)`: the first call on a class
   makes the proxy and keeps it in the class's own variable, and every
   later call gives the kept one. `new` gives an object, never nil.

   The model keeps the variable as none until it is written. A call
   never gives nil (`never_nil`), a second call gives what the first gave
   (`a_second_call_gives_the_first`). The variable is the class's own,
   so each class keeps its own proxy, which the conformance sees. Ruby decodes what the conformance saw. -/
namespace Sigfactory.AnyInstance

variable {P : Type}

/-- `@any_instance ||= AnyInstance.new(self)`: what it gives, and the
    variable after it. `made` is the proxy that `new` would make. -/
def anyInstance (made : P) (kept : Option P) : P × Option P :=
  match kept with
  | some proxy => (proxy, kept)
  | none => (made, some made)

theorem never_nil (made : P) (kept : Option P) : (anyInstance made kept).2.isSome = true := by
  cases kept <;> rfl

theorem a_second_call_gives_the_first (made made' : P) (kept : Option P) :
    (anyInstance made' (anyInstance made kept).2).1 = (anyInstance made kept).1 := by
  cases kept <;> rfl

/-- The checker `certify` asks about one run: the class of the proxy,
    and whether a second call on the class and a call on another class
    gave the same object and another one. -/
def agrees (proxy : String) (repeated separate : Bool) : Bool :=
  proxy == "Mocha::ClassMethods::AnyInstance" && repeated && separate

theorem agrees_sound (proxy : String) (repeated separate : Bool) (h : agrees proxy repeated separate = true) :
    proxy = "Mocha::ClassMethods::AnyInstance" ∧ repeated = true ∧ separate = true := by
  simp only [agrees, Bool.and_eq_true, beq_iff_eq] at h
  exact ⟨h.1.1, h.1.2, h.2⟩

end Sigfactory.AnyInstance

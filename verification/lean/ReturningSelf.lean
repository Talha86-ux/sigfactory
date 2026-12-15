namespace Sigfactory.ReturningSelf

inductive Body (Receiver : Type) where
  | identity
  | constant (value : Receiver)

def run {Receiver : Type} (body : Body Receiver) (receiver : Receiver) : Receiver :=
  match body with
  | .identity => receiver
  | .constant value => value

def Preserves {Receiver : Type} (body : Body Receiver) : Prop :=
  ∀ receiver : Receiver, run body receiver = receiver

-- This restates the definition of run; returning_self_certificates.rb invokes it by name.
theorem identity {Receiver : Type} : Preserves (Body.identity : Body Receiver) :=
  fun _ => rfl

theorem fixed_receiver_fails {Receiver : Type} (base child : Receiver) (different : base ≠ child) :
    ¬ Preserves (.constant base) := by
  intro h
  exact different (h child)

end Sigfactory.ReturningSelf

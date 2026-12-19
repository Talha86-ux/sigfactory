/- What self and the argument are in an application's configure block,
   for every application.

   `Rails::Railtie#configure` is `instance_eval(&block)`, which runs the
   block once with self the receiver and passes the receiver as its one
   argument. The model takes a block as a function of its self and its
   argument, and records each run. For every block and every receiver,
   configure runs it once, with both the receiver
   (`the_block_sees_the_application`). Ruby decodes what the conformance
   saw. -/
namespace Sigfactory.ConfigureBlock

variable {A R : Type}

/-- `configure` on `app`: the block's value, and the self and argument
    of each run. -/
def configure (block : A → A → R) (app : A) : R × List (A × A) := (block app app, [(app, app)])

theorem the_block_sees_the_application (block : A → A → R) (app : A) :
    (configure block app).2 = [(app, app)] := rfl

theorem configure_gives_the_block (block : A → A → R) (app : A) :
    (configure block app).1 = block app app := rfl

/-- The checker `certify` asks about one run: whether the block ran with
    self the receiver, got it as its argument, and ran once. -/
def agrees (receiver argument once : Bool) : Bool := receiver && argument && once

theorem agrees_sound (receiver argument once : Bool) (h : agrees receiver argument once = true) :
    receiver = true ∧ argument = true ∧ once = true := by
  simp only [agrees, Bool.and_eq_true] at h
  exact ⟨h.1.1, h.1.2, h.2⟩

end Sigfactory.ConfigureBlock

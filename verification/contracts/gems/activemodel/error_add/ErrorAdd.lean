/- What ActiveModel::Errors#add gives, for every application.

   The body makes one error with `Error.new`, raises with `strict:`,
   else appends that error to `@errors` and ends with it. `Error` in the
   body is ActiveModel::Error, which Active Model defines.

   So a call that returns gives the very error `Error.new` made, which
   is now the last error held (`gives_what_it_appended`), and a strict
   call never returns (`strict_raises`). The class of what it gives is
   the class `Error.new` makes, ActiveModel::Error, whatever the
   attribute, the type, and the options. Ruby decodes the observations
   of one run. -/
namespace Sigfactory.ErrorAdd

/-- How a call of `add` ends: it returns, with the errors now held and
    what it gives, or it raises. -/
inductive Outcome (E : Type) where
  | returned (held : List E) (gave : E)
  | raised

section
variable {E : Type}

/-- The body of `add`, with `made` the error `Error.new` made and
    `strict` whether `options[:strict]` is set. -/
def add (held : List E) (made : E) (strict : Bool) : Outcome E :=
  if strict then .raised else .returned (held ++ [made]) made

/-- A call that returns gives the error `Error.new` made, and it is the
    last error held. -/
theorem gives_what_it_appended (held held' : List E) (made gave : E) (strict : Bool)
    (h : add held made strict = .returned held' gave) : gave = made ∧ held'.getLast? = some gave := by
  unfold add at h
  split at h
  · cases h
  · cases h; simp

/-- A strict call raises, and gives nothing. -/
theorem strict_raises (held : List E) (made : E) : add held made true = .raised := rfl

/-- A call with no `strict:` returns. -/
theorem plain_returns (held : List E) (made : E) : add held made false = .returned (held ++ [made]) made := rfl

end

/-- The class `Error.new` makes. -/
def errorClass : String := "ActiveModel::Error"

/-- What the conformance saw: each call that returned gave an object of
    the class `Error.new` makes, which was the last error held, the
    written signature returns that class, and the strict call raised. -/
def agrees (rows : List (String × Bool)) (strict written : String) : Bool :=
  !rows.isEmpty && rows.all (fun (gave, last) => decide (gave = errorClass) && last) &&
    decide (written = errorClass) && decide (strict = "raised")

theorem agrees_sound (rows : List (String × Bool)) (strict written : String) (h : agrees rows strict written = true) :
    (∀ row ∈ rows, row.1 = errorClass ∧ row.2 = true) ∧ written = errorClass ∧ strict = "raised" := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact ⟨fun row hrow => h.1.1.2 row hrow, h.1.2, h.2⟩

end Sigfactory.ErrorAdd

/- A model's class methods called on its relation, for every
   application.

   A relation answers a name it defines itself (or a relation module of
   Active Record defines) with that method. For any other name its
   class-specific `method_missing`, or the method `generate_method`
   writes, runs `scoping { model.public_send(method, ...) }`, and
   `_scoping` yields, so the call gives what the model's public class
   method gives; a private class method raises through `public_send`.

   So a public class method whose name the relation does not answer is
   answered on the relation with the class method's own result
   (`forwards_the_class_method`), a name the relation answers keeps the
   relation's own method (`relation_method_first`), and a private one is
   not answered (`private_is_not_answered`). That is why the members are
   written only for the other names, and are a forward of the class
   method. Ruby decodes the notes of one run. -/
namespace Sigfactory.RelationClassMethods

section
variable {N V : Type}

/-- A call of `name` on a relation: the relation's own method when it
    answers the name, else the model's public class method run in
    scoping, else none (a raise). -/
def call (relationOwn : N → Option V) (classMethod : N → Option V) (isPublic : N → Bool) (name : N) : Option V :=
  match relationOwn name with
  | some value => some value
  | none => if isPublic name then classMethod name else none

theorem forwards_the_class_method (relationOwn classMethod : N → Option V) (isPublic : N → Bool) (name : N)
    (hown : relationOwn name = none) (hpublic : isPublic name = true) :
    call relationOwn classMethod isPublic name = classMethod name := by
  simp [call, hown, hpublic]

theorem relation_method_first (relationOwn classMethod : N → Option V) (isPublic : N → Bool) (name : N) (value : V)
    (hown : relationOwn name = some value) : call relationOwn classMethod isPublic name = some value := by
  simp [call, hown]

theorem private_is_not_answered (relationOwn classMethod : N → Option V) (isPublic : N → Bool) (name : N)
    (hown : relationOwn name = none) (hprivate : isPublic name = false) :
    call relationOwn classMethod isPublic name = none := by
  simp [call, hown, hprivate]

end

/-- What the run saw and wrote: a class method ran in the scoping of a relation,
    and no member the run wrote on a relation is a name the relation
    answers itself, or `new`. -/
def agrees (ranScoped : Bool) (reserved : List String) (members : List (List String)) : Bool :=
  ranScoped && members.all (fun names => names.all (fun name => !reserved.contains name && name != "new"))

theorem agrees_sound (ranScoped : Bool) (reserved : List String) (members : List (List String))
    (h : agrees ranScoped reserved members = true) :
    ranScoped = true ∧ ∀ names ∈ members, ∀ name ∈ names, name ∉ reserved ∧ name ≠ "new" := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, Bool.not_eq_true', bne_iff_ne, ne_eq] at h
  refine ⟨h.1, fun names hn name hm => ?_⟩
  obtain ⟨h1, h2⟩ := h.2 names hn name hm
  refine ⟨fun hmem => ?_, h2⟩
  rw [List.contains_iff_mem.mpr hmem] at h1
  cases h1

end Sigfactory.RelationClassMethods

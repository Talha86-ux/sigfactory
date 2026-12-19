/- What a class method of a CurrentAttributes subclass gives, for every
   application.

   `method_added` generates, for each public instance method, a class
   method that calls the method of the name on `instance` with the same
   arguments and block, and `method_missing` does the same for a method
   of an included module. `instance` is
   `current_instances[current_instances_key] ||= new`: the first call
   for a class makes the instance and keeps it under the class's key,
   and every later call gives the kept one.

   The model keeps the instances as a function from a key to an
   instance or none. A call through the class gives what the instance
   method gives on the kept instance (`class_call_is_the_instance_call`),
   two calls on one class reach the same instance
   (`one_instance_for_a_class`), and a call on one class leaves the
   instance of another class as it was (`a_subclass_has_its_own`). Ruby
   decodes what the conformance saw. -/
namespace Sigfactory.CurrentAttributes

variable {K I : Type} [DecidableEq K]

/-- `current_instances[key] ||= new`: the instance and the instances
    after the call. -/
def currentInstance (fresh : I) (key : K) (kept : K → Option I) : I × (K → Option I) :=
  match kept key with
  | some found => (found, kept)
  | none => (fresh, fun other => if other = key then some fresh else kept other)

/-- The class method: the instance method of the name on the instance,
    with the same arguments. -/
def classCall (method : I → A → R) (fresh : I) (key : K) (kept : K → Option I) (args : A) :
    R × (K → Option I) :=
  let (found, after) := currentInstance fresh key kept
  (method found args, after)

theorem class_call_is_the_instance_call (method : I → A → R) (fresh : I) (key : K)
    (kept : K → Option I) (args : A) :
    (classCall method fresh key kept args).1 = method (currentInstance fresh key kept).1 args := rfl

theorem one_instance_for_a_class (fresh fresh' : I) (key : K) (kept : K → Option I) :
    (currentInstance fresh' key (currentInstance fresh key kept).2).1 = (currentInstance fresh key kept).1 := by
  unfold currentInstance
  cases h : kept key with
  | some found => simp [h]
  | none => simp

theorem a_subclass_has_its_own (fresh : I) (key other : K) (kept : K → Option I) (ne : other ≠ key) :
    (currentInstance fresh key kept).2 other = kept other := by
  unfold currentInstance
  cases kept key <;> simp [ne]

/-- The kinds of class method the conformance calls. -/
inductive Seen where
  | aDef | argumentsAndABlock | includedModule | calledOnce | oneInstance | subclassOwnInstance | other
  deriving DecidableEq, Repr

def kinds : List Seen := [.aDef, .argumentsAndABlock, .includedModule, .calledOnce, .oneInstance, .subclassOwnInstance]

/-- The checker `certify` asks about one run: each kind the model
    speaks of was seen to give what the instance method gives, and no
    kind outside the model was seen. -/
def agrees (seen : List (Seen × Bool)) : Bool :=
  kinds.all (fun kind => seen.contains (kind, true)) && seen.all (fun (kind, same) => kind != .other && same)

theorem agrees_sound (seen : List (Seen × Bool)) (h : agrees seen = true) :
    (∀ kind ∈ kinds, (kind, true) ∈ seen) ∧ ∀ row ∈ seen, row.1 ≠ .other ∧ row.2 = true := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  refine ⟨h.1, fun row mem => ?_⟩
  have := h.2 row mem
  simp only [bne_iff_ne, ne_eq] at this
  exact this

end Sigfactory.CurrentAttributes

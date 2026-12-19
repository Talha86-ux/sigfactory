/- Which view a partial that a Turbo stream action renders runs in, for
   every application.

   `turbo_stream` is `Turbo::Streams::TagBuilder.new(self)`, which keeps
   the view that called it. Each action of a target calls `action` or
   `action_all`, which call `render_template` with the target, the
   content, the block, and the render's options. `render_template`
   renders the target when it answers `render_in`, then the content when
   there is any, then the block, and else the partial with the kept view.

   The model keeps of a call whether the target answers `render_in`,
   the content, whether a block is given, and the partial. For every
   view and every partial, a call with a target that answers no
   `render_in`, no content, and no block renders the partial in the view
   that called turbo_stream (`the_partial_runs_in_the_calling_view`), and
   content or such a target takes the partial's place
   (`content_comes_first`, `a_rendering_target_comes_first`). Ruby
   decodes what the conformance saw. -/
namespace Sigfactory.StreamPartials

variable {V P C : Type}

/-- What `render_template` renders. -/
inductive Rendered (V P C : Type) where
  | target
  | content (value : C)
  | block
  | ofPartial (name : P) (view : V)
  | nothing

def renderTemplate (view : V) (targetRenders : Bool) (content : Option C) (block : Bool) (named : Option P) :
    Rendered V P C :=
  if targetRenders then .target
  else match content with
    | some value => .content value
    | none => if block then .block else match named with
      | some name => .ofPartial name view
      | none => .nothing

theorem the_partial_runs_in_the_calling_view (view : V) (name : P) :
    renderTemplate view false (none : Option C) false (some name) = .ofPartial name view := rfl

theorem content_comes_first (view : V) (value : C) (block : Bool) (named : Option P) :
    renderTemplate view false (some value) block named = .content value := rfl

theorem a_rendering_target_comes_first (view : V) (content : Option C) (block : Bool) (named : Option P) :
    renderTemplate view true content block named = .target := rfl

/-- The checker `certify` asks about one run: for each action the
    contract names, whether the partial ran with the view that called
    turbo_stream. Every action is there, and each saw that view. -/
def agrees (actions : List String) (seen : List (String × Bool)) : Bool :=
  !actions.isEmpty && actions.all (fun action => seen.contains (action, true)) &&
    seen.all (fun (action, same) => actions.contains action && same)

theorem agrees_sound (actions : List String) (seen : List (String × Bool)) (h : agrees actions seen = true) :
    ∀ action ∈ actions, (action, true) ∈ seen := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  exact h.1.2

end Sigfactory.StreamPartials

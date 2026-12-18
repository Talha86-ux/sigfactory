import Lean
namespace SlotProjection

structure Slot where
  key : String
  baseline : String
  proposed : String
  deriving Lean.FromJson, DecidableEq

structure Group where
  key : String
  slots : List Slot
  premises : List String
  requiresKeys : List String
  deriving Lean.FromJson, DecidableEq

structure Input where
  available : List String
  groups : List Group
  deriving Lean.FromJson, DecidableEq

def compatible (s : Slot) :=
  !s.proposed.isEmpty && !s.proposed.contains "untyped" && s.proposed != "void" &&
    (s.baseline == "untyped" || s.baseline == s.proposed)

def eligible (facts : List String) (g : Group) :=
  !g.slots.isEmpty && !g.premises.isEmpty &&
    g.premises.all (facts.contains ·) && g.slots.all compatible

-- Sweep to closure. Cycles are allowed only when all their premises survive.
def sweep (gs : List Group) :=
  gs.filter fun g => g.requiresKeys.all fun k => gs.any fun d => d.key == k

def prune : Nat → List Group → List Group
  | 0, gs => gs
  | n+1, gs =>
    let next := sweep gs
    if next.length == gs.length then next else prune n next

def closed (gs : List Group) := gs.all fun g =>
  g.requiresKeys.all fun k => gs.any fun d => d.key == k

def select (i : Input) :=
  let candidates := i.groups.filter (eligible i.available)
  let live := prune candidates.length candidates
  if closed live then live else []

def emit (i : Input) (g : Group) (s : Slot) :=
  if g ∈ select i then s.proposed else s.baseline

theorem subset (n : Nat) (gs : List Group) : prune n gs ⊆ gs := by
  induction n generalizing gs with
  | zero => exact List.Subset.refl _
  | succ n ih =>
    rw [prune]
    have sub : sweep gs ⊆ gs := fun _ h => (List.mem_filter.mp h).1
    split
    · exact sub
    · exact List.Subset.trans (ih _) sub

theorem justified (mem : g ∈ select i) :
    g ∈ i.groups ∧ eligible i.available g = true := by
  simp only [select] at mem
  split at mem
  · exact List.mem_filter.mp (subset _ _ mem)
  · contradiction

theorem dependency (mem : g ∈ select i) (edge : k ∈ g.requiresKeys) :
    ∃ d ∈ select i, d.key = k := by
  have h : closed (select i) = true := by
    simp only [select]
    split
    · assumption
    · rfl
  have found := List.all_eq_true.mp (List.all_eq_true.mp h g mem) k edge
  simpa using found

theorem premise (mem : g ∈ select i) (req : k ∈ g.premises) : k ∈ i.available := by
  have h := (justified mem).2
  simp [eligible] at h
  exact h.1.2 k req

theorem compatibleSlot (mem : g ∈ select i) (slot : s ∈ g.slots) :
    s.baseline = "untyped" ∨ s.baseline = s.proposed := by
  have h := (justified mem).2
  have good : compatible s = true := List.all_eq_true.mp (Bool.and_eq_true_iff.mp h).2 s slot
  simpa using (Bool.and_eq_true_iff.mp good).2

theorem atomicGroup (mem : g ∈ select i) (s : Slot) : emit i g s = s.proposed := by
  simp [emit,mem]

theorem preserve (slot : s ∈ g.slots) (known : s.baseline ≠ "untyped") :
    emit i g s = s.baseline := by
  unfold emit
  split
  · rename_i h
    exact ((compatibleSlot h slot).resolve_left known).symm
  · rfl

theorem withdraw (req : k ∈ g.premises) (missing : k ∉ i.available) :
    g ∉ select i := fun h => missing (premise h req)

theorem withdrawCaller (dep : k ∈ g.requiresKeys)
    (missing : ∀ d ∈ select i, d.key ≠ k) : g ∉ select i := by
  intro h
  obtain ⟨d,mem,eq⟩ := dependency h dep
  exact missing d mem eq

#print axioms preserve
#print axioms withdraw
#print axioms withdrawCaller
#print axioms atomicGroup

private def sample : Input :=
  ⟨["api","route"],[
    ⟨"read",[⟨"return","untyped","String"⟩],["api"],[]⟩,
    ⟨"show",[⟨"x","Integer","Integer"⟩,⟨"return","untyped","String"⟩],["route"],["read"]⟩,
    ⟨"other",[⟨"x","Integer","String"⟩,⟨"return","untyped","String"⟩],["route"],[]⟩]⟩

#guard (select sample).map Group.key == ["read","show"]
#guard (select {sample with available := ["route"]}).length == 0
#guard (select {sample with available := ["api"]}).map Group.key == ["read"]

def checkInput (i : Input) : IO Unit := do
  let keys := i.groups.map Group.key
  unless keys.eraseDups.length == keys.length do throw (IO.userError "duplicate method")
  let mut additions := 0
  let live := select i
  for g in i.groups do
    let slots := g.slots.map Slot.key
    unless slots.eraseDups.length == slots.length && slots.contains "return" do
      throw (IO.userError "invalid slot inventory")
    if g ∈ live then
      additions := additions + (g.slots.filter (fun s => s.baseline == "untyped")).length
  IO.println s!"{i.groups.length} groups, {live.length} selected, {additions} new slots"
  IO.println (Lean.toJson (live.map Group.key)).compress
end SlotProjection

def main (args : List String) : IO Unit := do
  let [path] := args | throw (IO.userError "expected one JSON ledger")
  let raw ← IO.FS.readFile path
  let i ← IO.ofExcept (Lean.Json.parse raw >>= Lean.fromJson? (α := SlotProjection.Input))
  SlotProjection.checkInput i

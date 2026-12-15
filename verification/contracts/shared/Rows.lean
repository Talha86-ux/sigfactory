-- Recover evidence from a list check. Each caller chooses the order,
-- the key and what a row must prove.
namespace Sigfactory.Rows

theorem member {rows : List α} {test : α → Bool} {row : α}
    (ok : rows.all test = true) (inside : row ∈ rows) : test row = true :=
  List.all_eq_true.mp ok row inside

theorem covers [BEq α] [LawfulBEq α] {xs ys : List α}
    (ok : (xs.all (ys.contains ·) && ys.all (xs.contains ·)) = true) :
    (∀ x ∈ xs, x ∈ ys) ∧ (∀ y ∈ ys, y ∈ xs) := by
  rw [Bool.and_eq_true] at ok
  obtain ⟨left, right⟩ := ok
  exact ⟨fun _ h => List.contains_iff_mem.mp (member left h),
         fun _ h => List.contains_iff_mem.mp (member right h)⟩

theorem found [BEq β] [LawfulBEq β] {xs : List α} {row : α} {key : β}
    (field : α → β) (ok : xs.find? (fun x => field x == key) = some row) :
    field row = key ∧ row ∈ xs :=
  ⟨beq_iff_eq.mp (List.find?_some (p := fun x => field x == key) ok), List.mem_of_find?_eq_some ok⟩

end Sigfactory.Rows

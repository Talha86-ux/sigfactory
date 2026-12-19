/- What a one-line predicate of a model over a has_many by a foreign key
   gives, for every application.

   The method's body is `items.any? { |item| item.key == arg.id }`, or
   `items.find { |item| item.key == arg.id }&.reader`. `any?` gives true
   or false. `find` gives the first item whose key equals the id, or nil,
   and the safe read gives nil for nil and the reader's value else.

   The model takes the items as a list, the key and the id as values of
   one type with decidable equality, and the reader as a function to an
   optional value, since the contract types only a reader whose type
   allows nil. `any?` is a Bool for every input (`any_is_bool`), the read
   is nil or the reader's value of an item that matched
   (`find_read_is_nil_or_a_match`), and a match the key does not hold
   is never read (`no_match_reads_nil`). So `bool` and the reader's own
   nilable type hold the result. Ruby decodes the methods one run typed
   and the signatures it wrote. -/
namespace Sigfactory.Predicates

variable {I K V : Type} [DecidableEq K]

def any (items : List I) (key : I → K) (id : K) : Bool := items.any (fun item => key item == id)

def findRead (items : List I) (key : I → K) (id : K) (reader : I → Option V) : Option V :=
  (items.find? (fun item => key item == id)).bind reader

theorem any_is_bool (items : List I) (key : I → K) (id : K) :
    any items key id = true ∨ any items key id = false := by
  cases any items key id <;> simp

theorem find_read_is_nil_or_a_match (items : List I) (key : I → K) (id : K) (reader : I → Option V) :
    findRead items key id reader = none ∨
      ∃ item ∈ items, key item = id ∧ findRead items key id reader = reader item := by
  unfold findRead
  cases h : items.find? (fun item => key item == id) with
  | none => left; rfl
  | some item =>
    right
    refine ⟨item, List.mem_of_find?_eq_some h, ?_, rfl⟩
    simpa using List.find?_some h

theorem no_match_reads_nil (items : List I) (key : I → K) (id : K) (reader : I → Option V)
    (none_match : ∀ item ∈ items, key item ≠ id) : findRead items key id reader = none := by
  unfold findRead
  rw [List.find?_eq_none.mpr (by simpa using none_match)]
  rfl

/-- The checker `certify` asks about one run: for each typed method, the
    operation, the result the contract gave it, and the return the
    signatures wrote. `any?` gives `bool`; `find` gives the reader's
    type, which allows nil. -/
def agrees (rows : List (String × String × String)) : Bool :=
  rows.all (fun (operation, result, written) =>
    written == result &&
      ((operation == "any?" && result == "bool") ||
        (operation == "find" && result.toList.getLast? == some '?')))

theorem agrees_sound (rows : List (String × String × String)) (h : agrees rows = true) :
    ∀ row ∈ rows, row.2.2 = row.2.1 := by
  simp only [agrees, List.all_eq_true] at h
  intro row mem
  have := h row mem
  obtain ⟨operation, result, written⟩ := row
  simp only [Bool.and_eq_true, beq_iff_eq] at this
  exact this.1

end Sigfactory.Predicates

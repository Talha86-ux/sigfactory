/- A String as the value of an integer primary key, for every
   application.

   Every way from `find`, `find_by`, and `where` to the query binds the
   id with the key's type, whose `serialize` gives no value for a String
   that is not numeric and else the value's `to_i`, and a value out of
   the key's range finds no row. A loaded collection's `find` compares
   the id with each record's id as a String.

   So a String that is the text of an id finds what that id finds
   (`text_of_an_id_finds_the_same`, `several_texts_find_the_same`), and
   any other String that is not numeric finds no row
   (`non_numeric_finds_none`): the result is the record an Integer gives,
   or none, of the same type. The text of a String is kept abstract: the
   model asks only that the text of an Integer is numeric and reads back
   as that Integer, as Ruby's `to_s` and `to_i` do. Ruby decodes the
   observations of one run. -/
namespace Sigfactory.IntegerKeys

/-- A value given for the key: an Integer or a String. -/
inductive Given (S : Type) where
  | integer (value : Int)
  | text (value : S)

section
variable {S R : Type}

/-- `ActiveModel::Type::Integer#serialize`, with `numeric` the test of
    `non_numeric_string?` and `toI` the String's `to_i`. -/
def serialize (numeric : S → Bool) (toI : S → Int) : Given S → Option Int
  | .integer value => some value
  | .text value => if numeric value then some (toI value) else none

/-- The row a bound key finds: none for no value or a value out of the
    key's range, else the row of that id. -/
def find (numeric : S → Bool) (toI : S → Int) (inRange : Int → Bool) (rows : Int → Option R) (key : Given S) : Option R :=
  match serialize numeric toI key with
  | some id => if inRange id then rows id else none
  | none => none

/-- What Ruby's `to_s` and `to_i` give an Integer: its text is numeric
    and reads back as it. -/
def ReadsBack (numeric : S → Bool) (toI : S → Int) (textOf : Int → S) : Prop :=
  ∀ id, numeric (textOf id) = true ∧ toI (textOf id) = id

theorem text_of_an_id_finds_the_same (numeric : S → Bool) (toI : S → Int) (textOf : Int → S) (inRange : Int → Bool)
    (rows : Int → Option R) (h : ReadsBack numeric toI textOf) (id : Int) :
    find numeric toI inRange rows (.text (textOf id)) = find numeric toI inRange rows (.integer id) := by
  obtain ⟨hn, ht⟩ := h id
  simp [find, serialize, hn, ht]

theorem several_texts_find_the_same (numeric : S → Bool) (toI : S → Int) (textOf : Int → S) (inRange : Int → Bool)
    (rows : Int → Option R) (h : ReadsBack numeric toI textOf) (ids : List Int) :
    (ids.map (fun id => Given.text (textOf id))).map (find numeric toI inRange rows) =
      (ids.map Given.integer).map (find numeric toI inRange rows) := by
  simp [text_of_an_id_finds_the_same numeric toI textOf inRange rows h]

theorem non_numeric_finds_none (numeric : S → Bool) (toI : S → Int) (inRange : Int → Bool) (rows : Int → Option R)
    (value : S) (h : numeric value = false) : find numeric toI inRange rows (.text value) = none := by
  simp [find, serialize, h]

theorem out_of_range_finds_none (numeric : S → Bool) (toI : S → Int) (inRange : Int → Bool) (rows : Int → Option R)
    (key : Given S) (id : Int) (hs : serialize numeric toI key = some id) (h : inRange id = false) :
    find numeric toI inRange rows key = none := by
  simp [find, hs, h]

end

/-- What the conformance saw, in the order of the contract's SEEN: a
    numeric String found the record on the model, a relation, a
    collection loaded and not, with several ids, find_by, and where; a
    String that is not a number, and one out of range, found none. -/
def agrees (seen : List Bool) : Bool := seen.length = 9 && seen.all id

theorem agrees_sound (seen : List Bool) (h : agrees seen = true) : seen.length = 9 ∧ ∀ b ∈ seen, b = true := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq, id] at h
  exact h

end Sigfactory.IntegerKeys

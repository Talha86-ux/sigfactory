import Std

namespace Sigfactory.Capybara

inductive Kind where
  | session | element | optionalElement | bool | result | string | untyped
  deriving DecidableEq

/-- What a normal return is, from the locked method bodies.
`visit` and `within` stay untyped: `visit` returns whatever the driver returns,
and `within` returns whatever its block returns.
`check` and `uncheck` return an element, or nil when the label path finds the box already set. -/
def result (method : String) : Kind :=
  match method with
  | "page" => .session
  | "click_button" | "click_link" | "click_on" | "click_link_or_button" | "fill_in" | "select" => .element
  | "check" | "uncheck" => .optionalElement
  | "has_content?" | "has_text?" | "has_select?" => .bool
  | "all" | "find_all" => .result
  | "text" => .string
  | _ => .untyped

/-- A return as the RBS writes it, held to the model: true when the kind is the one
the locked bodies give. -/
def returns (method : String) (kind : Kind) : Bool := result method == kind

theorem returns_is_result (method : String) (kind : Kind) :
    returns method kind = true → kind = result method := by
  intro h
  simp [returns] at h
  exact h.symm

/-- The DSL methods are answered only by a test class that includes the DSL. -/
def answers (included : Bool) (methods : List String) (method : String) : Bool :=
  included && methods.contains method

theorem plain_answers_nothing (methods : List String) (method : String) :
    answers false methods method = false := by
  simp [answers]

theorem missing_name_rejected (methods : List String) (included : Bool)
    (absent : methods.contains "visitt" = false) :
    answers included methods "visitt" = false := by
  unfold answers
  rw [absent]
  cases included <;> rfl

theorem included_answers_listed (methods : List String) (method : String)
    (listed : methods.contains method = true) :
    answers true methods method = true := by
  unfold answers
  rw [listed]
  rfl

theorem page_is_session : result "page" = .session := by decide
theorem visit_stays_untyped : result "visit" = .untyped := by decide
theorem fill_in_is_element : result "fill_in" = .element := by decide
theorem text_is_string : result "text" = .string := by decide
theorem check_may_be_absent : result "check" = .optionalElement := by decide
theorem content_is_bool : result "has_content?" = .bool := by decide
theorem all_is_result : result "all" = .result := by decide
theorem within_stays_untyped : result "within" = .untyped := by decide

end Sigfactory.Capybara

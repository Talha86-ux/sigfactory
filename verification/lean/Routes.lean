import Std

namespace Sigfactory.Routes

abbrev Helper := String × List String × Bool
abbrev Shape := Nat × Bool × List String × List String

def plural (name : String) (actions : List String) : List Helper :=
  let single := (name.dropEnd 1).toString
  actions.flatMap fun action =>
    if action == "index" || action == "create" then [(name ++ "_path", [], true)]
    else if action == "new" then [("new_" ++ single ++ "_path", [], true)]
    else if action == "edit" then [("edit_" ++ single ++ "_path", ["id"], true)]
    else [(single ++ "_path", ["id"], true)]

def member (resource action : String) : Helper :=
  (action ++ "_" ++ (resource.dropEnd 1).toString ++ "_path", ["id"], true)

def nested (parent inner : String) (actions : List String) : List Helper :=
  let single := (parent.dropEnd 1).toString
  let name := single ++ "_" ++ inner ++ "_path"
  actions.map fun a =>
    let start := if a == "new" then "new_" else if a == "edit" then "edit_" else ""
    (start ++ name, [single ++ "_id"], true)

def sameCases [DecidableEq α] (expected observed : List α) : Bool :=
  expected.all observed.contains && observed.all expected.contains && decide observed.Nodup

def queryKeyAllowed (route : Helper) (key : String) : Bool :=
  !route.2.1.contains key && key != "anchor" && key != "format"

def shapes (route : Helper) (queryKeys : List String := []) : List Shape :=
  let (_, keys, formatSegment) := route
  let query := queryKeys.filter (queryKeyAllowed route)
  let options := "anchor" :: query
  let named := "anchor" :: "format" :: query
  [(keys.length, formatSegment, [], options), (keys.length, false, ["format"], options)] ++
    if keys.isEmpty then [] else [(0, false, keys, named)]

def accepts (shape : Shape) (positional : Nat) (keywords : List String) : Bool :=
  let (required, optional, needed, permitted) := shape
  decide (required ≤ positional ∧ positional ≤ required + optional.toNat) &&
    needed.all keywords.contains && keywords.all (needed ++ permitted).contains

theorem format_alone_does_not_fill_a_required_key
    (name key : String) (remaining : List String) (formatSegment : Bool)
    (notFormat : key ≠ "format") :
    (shapes (name, key :: remaining, formatSegment)).any (fun s => accepts s 0 ["format"]) = false := by
  simp [shapes, accepts, notFormat]

theorem query_key_cannot_replace_a_required_path_key (route : Helper) (key : String)
    (required : route.2.1.contains key = true) : queryKeyAllowed route key = false := by
  unfold queryKeyAllowed
  rw [required]
  rfl

theorem same_name_can_be_query_key_without_path_key :
    queryKeyAllowed ("search_path", [], true) "id" = true := rfl

theorem member_can_use_path_keyword :
    (shapes (member "parcels" "close")).any (fun s => accepts s 0 ["id", "format"]) = true := by decide

theorem root_has_no_positional_format :
    (shapes ("root_path", [], false)).any (fun s => accepts s 1 []) = false := by decide

end Sigfactory.Routes

import Std

namespace Sigfactory.ControllerResponses

inductive ReturnKind where
  | affirmative | integer
  deriving DecidableEq

abbrev Arm := String × ReturnKind

def choose (format : String) : List Arm → Option ReturnKind
  | [] => none
  | (key, value) :: remaining =>
      if format == key then some value else choose format remaining

def kinds (arms : List Arm) : List ReturnKind := arms.map Prod.snd

theorem selected_kind_comes_from_registered_arm (format : String) (arms : List Arm)
    (kind : ReturnKind) (chosen : choose format arms = some kind) : kind ∈ kinds arms := by
  induction arms with
  | nil => simp [choose] at chosen
  | cons arm remaining ih =>
    cases arm with
    | mk key value =>
      simp only [choose] at chosen
      split at chosen
      · simp_all [kinds]
      · exact List.mem_cons_of_mem _ (ih chosen)

def covers (arms : List Arm) (result : List ReturnKind) : Bool :=
  (kinds arms).all result.contains && result.all (kinds arms).contains && decide result.Nodup

theorem covered_wrapper_admits_selected_kind (format : String) (arms : List Arm)
    (declared : List ReturnKind) (chosen : ReturnKind)
    (certificate : covers arms declared = true) (result : choose format arms = some chosen) :
    declared.contains chosen = true := by
  simp only [covers, Bool.and_eq_true] at certificate
  exact List.all_eq_true.mp certificate.1.1 chosen
    (selected_kind_comes_from_registered_arm format arms chosen result)

theorem duplicate_uses_first :
    choose "html" [("html", .integer), ("html", .affirmative)] = some .integer := by decide

theorem unknown_format_has_no_selection (format : String) (arms : List Arm)
    (missing : ∀ arm ∈ arms, format ≠ arm.1) : choose format arms = none := by
  induction arms with
  | nil => rfl
  | cons arm remaining ih =>
    cases arm with
    | mk key value =>
      have first := missing (key, value) List.mem_cons_self
      simp [choose, first, ih (fun next member => missing next (List.mem_cons_of_mem _ member))]

end Sigfactory.ControllerResponses

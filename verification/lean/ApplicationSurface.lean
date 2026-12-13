import Std

namespace Sigfactory.ApplicationSurface

def application (cached registered : Option String) : Option String :=
  cached.or registered

theorem preboot_has_no_application : application none none = none := rfl

theorem registered_application_present (name : String) :
    application none (some name) = some name := rfl

theorem cached_application_preserved (name : String) (registered : Option String) :
    application (some name) registered = some name := rfl

def routeMethod {α : Type} (declared included : Option α) : Option α :=
  declared.or included

theorem included_helper_available {α : Type} (method : α) :
    routeMethod none (some method) = some method := rfl

theorem local_helper_takes_precedence {α : Type} (method : α) (included : Option α) :
    routeMethod (some method) included = some method := rfl

def assign {α : Type} (storage : String → Option α) (slot : String) (value : α) : String → Option α :=
  fun key => if key = slot then some value else storage key

theorem assignment_stores_argument {α : Type} (storage : String → Option α) (slot : String) (value : α) :
    assign storage slot value slot = some value := by
  simp [assign]

def forward {α β : Type} (lookup : String → Option (α → β)) (target : String) (input : α) : Option β :=
  (lookup target).map (fun call => call input)

theorem forwarding_preserves_result {α β : Type} (lookup : String → Option (α → β))
    (target : String) (call : α → β) (input : α) (h : lookup target = some call) :
    forward lookup target input = some (call input) := by
  simp [forward, h]

end Sigfactory.ApplicationSurface

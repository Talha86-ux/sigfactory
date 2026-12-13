-- The request helpers of ActionController::TestCase: each calls process
-- with its own HTTP method and forwards the rest of its keywords, so a
-- helper takes every keyword of process but method.
import Std

namespace Sigfactory.ControllerTest

def helperKeywords (process : List String) : List String :=
  process.filter (· != "method")

theorem helper_omits_method (process : List String) : "method" ∉ helperKeywords process := by
  simp [helperKeywords]

theorem helper_keeps (process : List String) (k : String) (h : k ∈ process) (hk : k ≠ "method") :
    k ∈ helperKeywords process := by
  simp [helperKeywords, h, hk]

theorem helper_adds_nothing (process : List String) (k : String) (h : k ∈ helperKeywords process) :
    k ∈ process := (List.mem_filter.mp h).1

end Sigfactory.ControllerTest

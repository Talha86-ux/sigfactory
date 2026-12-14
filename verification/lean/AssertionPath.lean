-- A finite chain of unconditional tail calls. An earlier statement can
-- fail, but cannot return normally from the enclosing method on its own.
import Std

namespace Sigfactory.AssertionPath

inductive Body where
  | literal (value : Bool)
  | call (callee : Body)

def result : Body → Bool
  | .literal v => v
  | .call callee => result callee

inductive Execution : Body → Option Bool → Prop where
  | abort (b : Body) : Execution b none
  | done (v : Bool) : Execution (.literal v) (some v)
  | tail {b : Body} {out : Option Bool} : Execution b out → Execution (.call b) out

theorem normal {b : Body} {v : Bool} (h : Execution b (some v)) : v = result b := by
  induction b with
  | literal value => cases h; rfl
  | call callee ih =>
    cases h with
    | tail h => exact ih h

theorem attainable (b : Body) : Execution b (some (result b)) := by
  induction b with
  | literal value => exact .done _
  | call callee ih => exact .tail ih

end Sigfactory.AssertionPath

-- What `rate_limit` does on a request: it builds a cache key from the
-- scope, an optional name, and the identity `by` gave, increments that
-- key, and runs `with` (by default raising TooManyRequests) only when
-- the count is present and greater than `to`.
namespace Sigfactory.RateLimit

/-- Join the non-empty parts with `:`, as Ruby's `Array#join` after `compact`. -/
def join (parts : List String) : String :=
  match parts with
  | [] => ""
  | [x] => x
  | x :: xs => x ++ ":" ++ join xs

/-- The cache key Rails builds: `"rate-limit"`, the scope, the name when
    present, and the identity string. -/
def cacheKey (scope : String) (name : Option String) (identity : String) : String :=
  join (["rate-limit", scope] ++ (match name with | some n => [n] | none => []) ++ [identity])

theorem cache_key_omits_a_missing_name :
    cacheKey "sessions" none "127.0.0.1" = "rate-limit:sessions:127.0.0.1" := by decide

theorem cache_key_keeps_a_name :
    cacheKey "sessions" (some "short-term") "127.0.0.1" =
      "rate-limit:sessions:short-term:127.0.0.1" := by decide

/-- Whether the incremented count exceeds the limit. A missing count, as
    when the store's `increment` returns nil, never exceeds. -/
def exceeded (to : Nat) (count : Option Nat) : Bool :=
  match count with
  | none => false
  | some n => decide (n > to)

theorem a_count_at_the_limit_is_allowed :
    exceeded 3 (some 3) = false := by decide

theorem a_count_above_the_limit_is_exceeded :
    exceeded 3 (some 4) = true := by decide

theorem a_missing_count_is_allowed :
    exceeded 3 none = false := by decide

/-- What one `rate_limiting` call does after the store answers. -/
inductive Outcome where
  | allowed
  | limited
  deriving DecidableEq

def rateLimiting (to : Nat) (count : Option Nat) : Outcome :=
  if exceeded to count then .limited else .allowed

theorem under_the_limit_leaves_the_request :
    rateLimiting 2 (some 2) = .allowed := by decide

theorem over_the_limit_runs_with :
    rateLimiting 2 (some 3) = .limited := by decide

theorem a_nil_increment_leaves_the_request :
    rateLimiting 2 none = .allowed := by decide

/-- One cache key the conformance measured. -/
structure KeyCase where
  scope : String
  named : Bool
  name : String
  identity : String
  key : String

/-- The name part as Rails holds it: present only when `named`. -/
def nameOf (row : KeyCase) : Option String :=
  if row.named then some row.name else none

/-- The checker of one observed cache key. -/
def checkKey (row : KeyCase) : Bool :=
  decide (cacheKey row.scope (nameOf row) row.identity = row.key)

theorem accepted_key_matches_the_model (row : KeyCase) (h : checkKey row = true) :
    cacheKey row.scope (nameOf row) row.identity = row.key := by
  simp [checkKey] at h
  exact h

/-- One exceeded / allowed outcome the conformance measured. -/
structure LimitCase where
  to : Nat
  held : Bool
  count : Nat
  limited : Bool

def countOf (row : LimitCase) : Option Nat :=
  if row.held then some row.count else none

/-- The checker of one observed rate_limiting outcome. -/
def checkLimit (row : LimitCase) : Bool :=
  decide (rateLimiting row.to (countOf row) = if row.limited then .limited else .allowed)

theorem accepted_limit_matches_the_model (row : LimitCase) (h : checkLimit row = true) :
    rateLimiting row.to (countOf row) = if row.limited then .limited else .allowed := by
  simp [checkLimit] at h
  exact h

/-- The default `with:` raises TooManyRequests when the limit is hit. -/
def checkTooMany (limited raised : Bool) : Bool :=
  decide (limited = true → raised = true)

theorem a_limited_request_raises_by_default :
    checkTooMany true true = true := by decide

theorem a_limited_request_without_the_error_is_refused :
    checkTooMany true false = false := by decide

/-- `by:` and `with:` run on the controller instance, as `instance_exec`
    and `send` do for a Symbol. -/
def onController (bySelf withSelf : Bool) : Bool :=
  bySelf && withSelf

theorem both_lambdas_run_on_the_controller (bySelf withSelf : Bool)
    (h : onController bySelf withSelf = true) : bySelf = true ∧ withSelf = true :=
  Bool.and_eq_true_iff.mp h

end Sigfactory.RateLimit

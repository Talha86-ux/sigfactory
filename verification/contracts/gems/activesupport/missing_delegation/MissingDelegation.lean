import Std

-- The dispatch of a method that delegate_missing_to generates: a method
-- of the owner comes first, a public method of a present target is
-- forwarded, and an absent target gives nil or raises by the nil policy.
namespace Sigfactory.MissingDelegation

inductive DelegationDispatch where
  | existing
  | forwarded
  | absentNil
  | absentError
  | missingMethod
  deriving DecidableEq

def delegateMissing (existing targetPresent targetPublic allowNil : Bool) : DelegationDispatch :=
  if existing then .existing
  else if targetPresent then
    if targetPublic then .forwarded else .missingMethod
  else if allowNil then .absentNil else .absentError

theorem delegation_preserves_existing (present visible allowNil : Bool) :
    delegateMissing true present visible allowNil = .existing := rfl

theorem delegation_forwards_public (allowNil : Bool) :
    delegateMissing false true true allowNil = .forwarded := rfl

theorem delegation_preserves_nil_policy (allowNil : Bool) :
    delegateMissing false false false allowNil = if allowNil then .absentNil else .absentError := rfl

end Sigfactory.MissingDelegation

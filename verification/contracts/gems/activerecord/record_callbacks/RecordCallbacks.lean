/- Check the receiver on the block alone. The callback result and the
   arguments of other registrations remain unknown. -/
namespace Sigfactory.RecordCallbacks

def receiver : String := "(*untyped) ?{ (*untyped, **untyped) [self: instance] -> untyped } -> untyped"

def onRecord (seen : Bool) (types : List String) : Bool :=
  seen && types == [receiver]

theorem one_receiver {seen types} (ok : onRecord seen types = true) :
    seen = true ∧ types = [receiver] := by
  simpa [onRecord] using ok

end Sigfactory.RecordCallbacks

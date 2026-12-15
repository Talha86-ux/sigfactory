/- Check that the block receiver seen in a request agrees with the one
   given to the checker. Ruby reads the RBS and the exact annotation. -/
namespace Sigfactory.ActionCallbacks

def onInstance (observed declared : Bool) : Bool := observed && declared

theorem same_receiver (observed declared : Bool)
    (h : onInstance observed declared = true) : observed = true ∧ declared = true :=
  Bool.and_eq_true_iff.mp h

end Sigfactory.ActionCallbacks

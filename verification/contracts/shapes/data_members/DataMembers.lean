/- Check both the parent and the readers of each generated class.
   Ruby decodes the signatures and matches block notes to source lines. -/
namespace Sigfactory.DataMembers

def dataClass (parent readers : Bool) : Bool := parent && readers

theorem has_both (p r : Bool) (h : dataClass p r = true) :
    p = true ∧ r = true := Bool.and_eq_true_iff.mp h

end Sigfactory.DataMembers

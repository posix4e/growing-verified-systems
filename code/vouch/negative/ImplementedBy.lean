import Vouch.Gate
/-! Negative control: compiled code that differs from the proved definition must fail the gate. -/
namespace Vouch
def negativeControlApproveAll (_ : Limits) (l : Ledger) (_ : Request) : Decision := .approved l
@[implemented_by negativeControlApproveAll]
def negativeControlStep (lim : Limits) (l : Ledger) (req : Request) : Decision := step lim l req
end Vouch
#assert_all_axioms Vouch
-- expect: Vouch.negativeControlStep is implemented_by Vouch.negativeControlApproveAll

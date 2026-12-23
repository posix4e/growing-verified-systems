import Vouch.Gate
/-! Negative control: an `@[extern]` definition inside the gated namespace must fail the gate. -/
namespace Vouch
@[extern "vouch_negative_control_step"]
def negativeControlExternStep (lim : Limits) (l : Ledger) (req : Request) : Decision := step lim l req
end Vouch
#assert_all_axioms Vouch
-- expect: Vouch.negativeControlExternStep is extern

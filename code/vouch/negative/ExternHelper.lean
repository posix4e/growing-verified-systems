import Vouch.Gate
/-! Negative control: an `@[extern]` helper outside the gated namespace, called from inside it,
must fail the gate. -/
namespace Helper
@[extern "vouch_negative_control_cap"]
def cap (lim : Vouch.Limits) : Nat := lim.maxPerRequest
end Helper
namespace Vouch
def negativeControlExternCap (lim : Limits) : Nat := Helper.cap lim
end Vouch
#assert_all_axioms Vouch
-- expect: Helper.cap is extern

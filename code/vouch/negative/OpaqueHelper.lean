import Vouch.Gate
/-! Negative control: an `opaque` helper outside the gated namespace, used from inside it, must
fail the gate. -/
namespace Helper
opaque cap : Vouch.Limits → Nat
end Helper
namespace Vouch
def negativeControlOpaqueCap (lim : Limits) : Nat := Helper.cap lim
end Vouch
#assert_all_axioms Vouch
-- expect: Helper.cap is opaque

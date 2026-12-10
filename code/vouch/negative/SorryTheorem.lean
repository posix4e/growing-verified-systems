import Vouch.Gate
/-! Negative control: a theorem closed with `sorry` must fail the gate. -/
namespace Vouch
theorem negative_control_theorem (lim : Limits) : lim.maxPerRequest ≤ lim.maxLifetime := sorry
end Vouch
#assert_all_axioms Vouch
-- expect: Vouch.negative_control_theorem depends on sorryAx

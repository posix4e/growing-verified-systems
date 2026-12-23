import Vouch.Gate
/-! Negative control: a theorem resting on a custom axiom must fail the gate. -/
namespace Vouch
axiom negativeControlAxiom : ∀ lim : Limits, lim.maxPerRequest ≤ lim.maxLifetime
theorem negative_control_axiom (lim : Limits) : lim.maxPerRequest ≤ lim.maxLifetime :=
  negativeControlAxiom lim
end Vouch
#assert_all_axioms Vouch
-- expect: Vouch.negative_control_axiom depends on Vouch.negativeControlAxiom

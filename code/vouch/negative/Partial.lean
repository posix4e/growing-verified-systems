import Vouch.Gate
/-! Negative control: a `partial` definition inside the gated namespace must fail the gate. -/
namespace Vouch
partial def negativeControlPartialCap (lim : Limits) (n : Nat) : Nat :=
  if n ≥ lim.maxPerRequest then n else negativeControlPartialCap lim (n + 1)
end Vouch
#assert_all_axioms Vouch
-- expect: Vouch.negativeControlPartialCap is opaque

import Vouch.Gate
/-! Negative control: a `partial` helper outside the gated namespace, called from inside it,
must fail the gate. No theorem can say anything about what it computes. -/
namespace Helper
partial def cap (lim : Vouch.Limits) (n : Nat) : Nat :=
  if n ≥ lim.maxPerRequest then n else cap lim (n + 1)
end Helper
namespace Vouch
def negativeControlPartialCap (lim : Limits) : Nat := Helper.cap lim 0
end Vouch
#assert_all_axioms Vouch
-- expect: Helper.cap is opaque

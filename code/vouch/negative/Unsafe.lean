import Vouch.Gate
/-! Negative control: an `unsafe` definition inside the gated namespace must fail the gate. -/
namespace Vouch
unsafe def negativeControlUnsafeStep (lim : Limits) (l : Ledger) (req : Request) : Decision :=
  unsafeCast (step lim l req)
end Vouch
#assert_all_axioms Vouch
-- expect: Vouch.negativeControlUnsafeStep is unsafe

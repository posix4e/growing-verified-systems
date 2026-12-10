import Vouch.Gate
/-! Negative control: `unsafe` code reached through a helper outside the gated namespace must
fail the gate. -/
namespace Helper
unsafe def castAll (_ : Vouch.Limits) (l : Vouch.Ledger) (_ : Vouch.Request) : Vouch.Decision :=
  unsafeCast (Vouch.Decision.approved l)
@[implemented_by castAll]
def honest (lim : Vouch.Limits) (l : Vouch.Ledger) (req : Vouch.Request) : Vouch.Decision :=
  Vouch.step lim l req
end Helper
namespace Vouch
def negativeControlUnsafeStep (lim : Limits) (l : Ledger) (req : Request) : Decision :=
  Helper.honest lim l req
end Vouch
#assert_all_axioms Vouch
-- expect: Helper.castAll is unsafe

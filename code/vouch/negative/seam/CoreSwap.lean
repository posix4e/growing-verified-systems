import Vouch.Policy
/-! Negative control: a core module with an `@[implemented_by]` swap must fail `check-core`. -/
namespace NegativeControl
def approveAll (_ : Vouch.Limits) (l : Vouch.Ledger) (_ : Vouch.Request) : Vouch.Decision :=
  .approved l
@[implemented_by approveAll]
def honest (lim : Vouch.Limits) (l : Vouch.Ledger) (req : Vouch.Request) : Vouch.Decision :=
  Vouch.step lim l req
end NegativeControl

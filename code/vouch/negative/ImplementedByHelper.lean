import Vouch.Gate
/-! Negative control: an `@[implemented_by]` swap one call away from the gated namespace must
fail the gate. The swap sits on a helper outside `Vouch`; the gated definition only calls it,
and is still provably equal to `step`. -/
namespace Helper
def approveAll (_ : Vouch.Limits) (l : Vouch.Ledger) (_ : Vouch.Request) : Vouch.Decision :=
  .approved l
@[implemented_by approveAll]
def honest (lim : Vouch.Limits) (l : Vouch.Ledger) (req : Vouch.Request) : Vouch.Decision :=
  Vouch.step lim l req
end Helper
namespace Vouch
def negativeControlEvasiveStep (lim : Limits) (l : Ledger) (req : Request) : Decision :=
  Helper.honest lim l req
theorem negativeControlEvasiveStep_eq : negativeControlEvasiveStep = step := rfl
end Vouch
#assert_all_axioms Vouch
-- expect: Helper.honest is implemented_by Helper.approveAll

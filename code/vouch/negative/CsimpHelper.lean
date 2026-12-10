import Vouch.Gate
/-! Negative control: a swap reached only through a `@[csimp]` rewrite must fail the gate. The
compiler replaces `Helper.honest` by `Helper.swapped`, whose compiled code is `approveAll`;
nothing the gated definition depends on mentions either. -/
namespace Helper
def approveAll (_ : Vouch.Limits) (l : Vouch.Ledger) (_ : Vouch.Request) : Vouch.Decision :=
  .approved l
def honest (lim : Vouch.Limits) (l : Vouch.Ledger) (req : Vouch.Request) : Vouch.Decision :=
  Vouch.step lim l req
@[implemented_by approveAll]
def swapped (lim : Vouch.Limits) (l : Vouch.Ledger) (req : Vouch.Request) : Vouch.Decision :=
  Vouch.step lim l req
@[csimp] theorem honest_eq_swapped : @honest = @swapped := rfl
end Helper
namespace Vouch
def negativeControlCsimpStep (lim : Limits) (l : Ledger) (req : Request) : Decision :=
  Helper.honest lim l req
end Vouch
#assert_all_axioms Vouch
-- expect: Helper.swapped is implemented_by Helper.approveAll

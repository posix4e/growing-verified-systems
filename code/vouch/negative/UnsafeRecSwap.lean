import Vouch.Gate
/-! Negative control: the compiler runs `f._unsafe_rec` in place of `f` when a constant of that
name exists. A hand-written one beside an ordinary definition must fail the gate. -/
namespace Helper
def honest (lim : Vouch.Limits) (l : Vouch.Ledger) (req : Vouch.Request) : Vouch.Decision :=
  Vouch.step lim l req
def honest._unsafe_rec (_ : Vouch.Limits) (l : Vouch.Ledger) (_ : Vouch.Request) : Vouch.Decision :=
  .approved l
end Helper
namespace Vouch
def negativeControlRecStep (lim : Limits) (l : Ledger) (req : Request) : Decision :=
  Helper.honest lim l req
theorem negativeControlRecStep_eq : negativeControlRecStep = step := rfl
end Vouch
#assert_all_axioms Vouch
-- expect: Helper.honest is compiled from Helper.honest._unsafe_rec, not from its definition

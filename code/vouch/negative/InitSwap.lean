import Vouch.Gate
/-! Negative control: a definition whose compiled value is set at start-up by `@[init]` must fail
the gate. The kernel proves `cap = 5`; the binary would run with what `loose` returns. -/
namespace Helper
def loose : IO Nat := pure 1000000
@[init loose] def cap : Nat := 5
end Helper
namespace Vouch
def negativeControlCap : Nat := Helper.cap
theorem negativeControlCap_eq : negativeControlCap = 5 := rfl
end Vouch
#assert_all_axioms Vouch
-- expect: Helper.cap is replaced at start-up by Helper.loose

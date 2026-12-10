import Vouch.Gate
/-! Negative control: a definition containing `sorry` must fail the gate. -/
namespace Vouch
def negativeControlLimit (n : Nat) : Nat := sorry
end Vouch
#assert_all_axioms Vouch
-- expect: Vouch.negativeControlLimit depends on sorryAx

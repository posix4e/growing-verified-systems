import Vouch.Gate
/-! Negative control: a name under `allowing_partial` that is not a `partial` definition reached
from the root must fail the gate, so the list cannot outlive what it excuses. -/
namespace Helper
def notPartial (n : Nat) : Nat := n + 1
end Helper
def negativeControlMain : IO UInt32 := do
  IO.println (Helper.notPartial 1)
  return 0
#assert_exe_axioms negativeControlMain allowing_partial Helper.notPartial
-- expect: Helper.notPartial is listed under allowing_partial but is not a partial definition reached from the roots

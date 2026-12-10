import Vouch.Gate
/-! Negative control: `allowing_partial` goes by full name, so a `private partial` definition
that only shares the listed name must fail the gate. -/
namespace Helper
private partial def spin (n : Nat) : IO Nat := if n == 0 then pure 0 else spin (n - 1)
def run : IO Nat := spin 3
end Helper
def negativeControlMain : IO UInt32 := do
  IO.println (← Helper.run)
  return 0
#assert_exe_axioms negativeControlMain allowing_partial Helper.spin
-- expect: Helper.spin is opaque

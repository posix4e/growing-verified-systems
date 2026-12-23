import Vouch.Gate
/-! Negative control: an executable entry point may reach `partial` code only where the gate
names it. A `partial` definition the gate was not told about must fail the executable gate. -/
namespace Helper
partial def listed (n : Nat) : IO Unit := do
  if n > 0 then listed (n - 1)
partial def unlisted (n : Nat) : IO Unit := do
  if n > 0 then unlisted (n - 1)
end Helper
def negativeControlMain : IO UInt32 := do
  Helper.listed 1
  Helper.unlisted 1
  return 0
#assert_exe_axioms negativeControlMain allowing_partial Helper.listed
-- expect: gate failed for 1 constant(s)
-- expect: Helper.unlisted is opaque

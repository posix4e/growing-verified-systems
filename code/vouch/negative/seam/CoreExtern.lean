/-! Negative control: a core module with an `@[extern]` definition must fail `check-core`. -/
namespace NegativeControl
@[extern "vouch_negative_control_cap"]
def cap (n : Nat) : Nat := n
end NegativeControl

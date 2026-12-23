/-! Negative control: a core module with a `sorry` must fail `check-core`. -/
namespace NegativeControl
theorem cap_le (n : Nat) : n ≤ 0 := sorry
end NegativeControl

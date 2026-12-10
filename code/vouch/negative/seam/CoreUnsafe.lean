/-! Negative control: a core module with an `unsafe` definition must fail `check-core`. -/
namespace NegativeControl
unsafe def cap (n : Nat) : Nat := unsafeCast n
end NegativeControl

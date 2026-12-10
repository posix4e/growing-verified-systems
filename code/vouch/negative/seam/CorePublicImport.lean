module
public import Std.Internal.UV
/-! Negative control: a core module importing the libuv bindings with `public import` must fail
`check-core`. -/
namespace NegativeControl
public def cap : Nat := 1
end NegativeControl

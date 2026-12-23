import Vouch.Policy import Std.Internal.UV
/-! Negative control: a core module importing the libuv bindings as the second import on one line
must fail `check-core`. -/
namespace NegativeControl
def cap : Nat := 1
end NegativeControl

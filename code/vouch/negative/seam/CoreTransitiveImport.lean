import Relay
/-! Negative control: a core module reaching the socket stack through one intermediate import
must fail `check-core`. -/
namespace NegativeControl
def cap : Nat := Relay.port
end NegativeControl

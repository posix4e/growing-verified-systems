/-! Negative control: a core module defining `BaseIO` / `EIO` values, without ever writing the
token `IO` on its own, must fail `check-core`. -/
namespace NegativeControl
def clock : BaseIO Nat := pure 0
def readCap : EIO String Nat := throw "offline"
end NegativeControl

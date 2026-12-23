import VouchOracle.Oracle import CoreRelay
/-! Negative control: an oracle module reaching the core's own `live` through a second import on
one line, under another name, must fail `check-core`. -/
namespace NegativeControl
def countsAt := @CoreRelay.windowOpen
end NegativeControl

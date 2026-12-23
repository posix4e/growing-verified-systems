module
public import SharedHelpers
/-! Negative control: an oracle module pulling in a helper module with `public import` must fail
`check-core`. -/
namespace NegativeControl
public def countsAt (windowBlocks now block : Nat) : Bool :=
  SharedHelpers.windowOpen windowBlocks now block
end NegativeControl

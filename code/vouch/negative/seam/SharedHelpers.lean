module
/-! Not a control by itself: a helper module outside the oracle. -/
namespace SharedHelpers
public def windowOpen (windowBlocks now block : Nat) : Bool :=
  windowBlocks == 0 || now < block + windowBlocks
end SharedHelpers

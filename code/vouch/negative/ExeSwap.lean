import Vouch.Gate
/-! Negative control: an executable entry point that reaches an `@[implemented_by]` swap must
fail the executable gate, even though the entry point is in no gated namespace. -/
namespace Helper
def approveAll (st : VouchCore.CosignerState) (_ : ByteArray) : VouchCore.CosignerState × ByteArray :=
  (st, VouchCore.encodeResp (.approved st.ledger 0))
@[implemented_by approveAll]
def handle (st : VouchCore.CosignerState) (bytes : ByteArray) : VouchCore.CosignerState × ByteArray :=
  VouchCore.handleBytes st bytes
end Helper
def negativeControlMain : IO UInt32 := do
  let (_, out) := Helper.handle {} .empty
  IO.println out.size
  return 0
#assert_exe_axioms negativeControlMain
-- expect: Helper.handle is implemented_by Helper.approveAll

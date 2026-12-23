import Vouch.Gate
import VouchApp.App
import VouchApp.Spec

/-! # VouchApp.Gate: Binary-integrity & axiom gate across `Vouch`, `VouchCore`, and `VouchApp`

Uses `Vouch.Gate`'s stricter `#assert_all_axioms` command (checking every definition as well as
every theorem, and everything outside the toolchain they lead to, `LeanNative` included, and
rejecting `sorryAx`, custom axioms, `implemented_by`, `extern`, `unsafe`, and `partial`). The one
`partial` definition it accepts is the app's socket read loop, which no theorem mentions. -/

-- #region app_gate
#assert_axioms VouchApp.init_inv
#assert_axioms VouchApp.update_inv
#assert_axioms VouchApp.view_sat
#assert_axioms VouchApp.reachable_inv
#assert_axioms VouchApp.reachable_spends_safe
#assert_axioms VouchApp.cosigner_cmd_requires_biometric
#assert_axioms VouchApp.coupled_spends_safe
#assert_all_axioms Vouch VouchCore VouchApp allowing_partial VouchApp.recvReplyFrame
-- #endregion app_gate

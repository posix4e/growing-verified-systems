import Vouch.Gate
import VouchApp.App
import VouchApp.Spec

/-! # VouchApp.Gate: Binary-integrity & axiom gate across `Vouch`, `VouchCore`, and `VouchApp`

Uses `Vouch.Gate`'s stricter `#assert_all_axioms` command (checking every definition as well as
every theorem, and rejecting `sorryAx`, custom axioms, `implemented_by`, `extern`, and `unsafe`). -/

-- #region app_gate
#assert_axioms VouchApp.init_inv
#assert_axioms VouchApp.update_inv
#assert_axioms VouchApp.view_sat
#assert_axioms VouchApp.reachable_inv
#assert_axioms VouchApp.reachable_spends_safe
#assert_axioms VouchApp.cosigner_cmd_requires_biometric
#assert_all_axioms Vouch VouchCore VouchApp
-- #endregion app_gate

import Vouch.Audit
import Vouch.Proofs
import VouchCore.WireProofs

/-! # Vouch.Gate: Axiom gate enforcing zero `sorry`, zero extra axioms, and no swapped implementations

The commands are defined in `Vouch/Audit.lean`. `#assert_all_axioms` checks every constant under
the listed namespaces and every constant outside the toolchain that any of them leads to. -/

-- #region gate
#assert_axioms Vouch.step_approved_iff
#assert_axioms Vouch.step_approves
#assert_axioms Vouch.apply_refused
#assert_axioms Vouch.approvals_safe
#assert_axioms VouchCore.decodeReq_encodeReq
#assert_axioms VouchCore.decodeResp_encodeResp
#assert_axioms VouchCore.handleReq_refused_unchanged
#assert_axioms VouchCore.wire_approvals_safe
#assert_axioms VouchCore.bytes_approvals_safe
#assert_all_axioms Vouch VouchCore
-- #endregion gate

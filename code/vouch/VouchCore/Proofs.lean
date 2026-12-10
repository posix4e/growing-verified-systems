import Vouch.Proofs
import VouchCore.Policy

/-! # VouchCore.Proofs: Verified policy safety theorems under `VouchCore` -/

namespace VouchCore

export Vouch (
  covers
  Safe
  Tracks
  step_approved_iff
  step_approves
  step_approved_safe
  approvals_safe
  apply_refused
)

end VouchCore
